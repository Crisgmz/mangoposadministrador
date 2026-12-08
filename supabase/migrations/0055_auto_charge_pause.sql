-- ============================================================================
-- Migración 0055 — Pausar el cobro automático de un negocio (migración de
-- clientes).
--
-- POR QUÉ
-- Hay clientes que vienen del sistema anterior con la tarjeta ya registrada
-- aquí y que todavía pagan allá. Si el cron también les cobra, el cargo sale
-- doble. Suspender o cancelar la suscripción no sirve: bloquea el POS.
--
-- QUÉ
--   1) admin_set_auto_charge_pause(negocio, pausar, razón, próximo cobro?)
--      Pausar: memberships.auto_charge_paused_at = now() en la membresía
--      ancla. El cron no la encola y azul-charge-subscription / azul-charge-now
--      no cobran (mangospos 20261207_0001). La tarjeta queda guardada, el
--      estado de la suscripción y el acceso al POS no cambian.
--      Reanudar: exige la fecha del próximo cobro (hoy o después). Así el cron
--      no cobra de golpe los meses que el cliente pagó en el sistema viejo:
--      con next_billing_date en el pasado cobraría un mes atrasado al otro día.
--      Pausar lo ya pausado (o reanudar lo activo) no cambia nada.
--      Razón obligatoria en noc_audit_log, no en memberships (la app del
--      cliente lee esa fila).
--   2) admin_get_business_billing — igual que 0043 + auto_charge_paused_at y
--      la razón de la pausa.
--   3) admin_billing_matrix — igual que 0043 + auto_charge_paused_at (la
--      matriz no debe mostrar "listo para cobro" a un pausado).
--
-- Los cobros que hace el operador a mano (cobrar facturas a la tarjeta, 0054)
-- no se frenan: son una decisión explícita.
--
-- Solo operadores. DEPENDE de 0043 y de mangospos 20261207_0001. Idempotente.
--
-- ROLLBACK: correr de nuevo las secciones 3 y 6 de 0043 y
--   drop function if exists public.admin_set_auto_charge_pause(uuid, boolean, text, date);
-- ============================================================================

begin;

-- ---------------------------------------------------------------------------
-- 0) Guard
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'memberships'
       and column_name = 'auto_charge_paused_at'
  ) then
    raise exception 'Falta mangospos 20261207_0001_auto_charge_pause.sql. Aplicarla antes que 0055.';
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 1) admin_set_auto_charge_pause
-- ---------------------------------------------------------------------------
create or replace function public.admin_set_auto_charge_pause(
  p_business_id       uuid,
  p_paused            boolean,
  p_reason            text,
  p_next_billing_date date default null
) returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_reason     text := trim(coalesce(p_reason, ''));
  v_today      date := (now() at time zone 'America/Santo_Domingo')::date;
  v_membership public.memberships;
  v_after      public.memberships;
begin
  if not public.is_platform_operator() then
    raise exception 'No autorizado' using errcode = '42501';
  end if;

  if p_paused is null then
    raise exception 'Falta indicar si se pausa o se reanuda' using errcode = '22023';
  end if;

  if v_reason = '' then
    raise exception 'La razón es obligatoria' using errcode = '22023';
  end if;

  select * into v_membership
    from public.memberships
   where business_id = p_business_id
     and is_billing_anchor = true
   limit 1
     for update;

  if v_membership.id is null then
    raise exception 'El negocio no tiene suscripción configurada: no hay cobro automático que pausar.'
      using errcode = 'P0001';
  end if;

  if p_paused then
    if v_membership.auto_charge_paused_at is not null then
      return public.admin_get_business_billing(p_business_id);
    end if;

    update public.memberships
       set auto_charge_paused_at = now()
     where id = v_membership.id
    returning * into v_after;
  else
    if v_membership.auto_charge_paused_at is null then
      return public.admin_get_business_billing(p_business_id);
    end if;

    if p_next_billing_date is null then
      raise exception 'Para reanudar indica la fecha del próximo cobro.' using errcode = '22023';
    end if;
    if p_next_billing_date < v_today then
      raise exception 'El próximo cobro no puede ser antes de hoy (%).', to_char(v_today, 'DD/MM/YYYY')
        using errcode = '22023';
    end if;

    update public.memberships
       set auto_charge_paused_at = null,
           next_billing_date     = p_next_billing_date
     where id = v_membership.id
    returning * into v_after;
  end if;

  insert into public.noc_audit_log (
    user_id, action, target_resource, target_id, business_id, payload
  )
  values (
    auth.uid(),
    case when p_paused then 'subscription.auto_charge_paused'
         else 'subscription.auto_charge_resumed' end,
    'memberships',
    v_membership.id,
    p_business_id,
    jsonb_build_object(
      'reason', v_reason,
      'before', jsonb_build_object(
        'auto_charge_paused_at', v_membership.auto_charge_paused_at,
        'next_billing_date',     v_membership.next_billing_date,
        'billing_status',        v_membership.billing_status
      ),
      'after', jsonb_build_object(
        'auto_charge_paused_at', v_after.auto_charge_paused_at,
        'next_billing_date',     v_after.next_billing_date,
        'billing_status',        v_after.billing_status
      )
    )
  );

  return public.admin_get_business_billing(p_business_id);
end;
$$;

comment on function public.admin_set_auto_charge_pause(uuid, boolean, text, date) is
  'Pausa o reanuda el cobro automático de la mensualidad de un negocio sin tocar su tarjeta ni su acceso (migración de clientes que pagan en otro sistema). Reanudar exige el próximo cobro. Solo operadores; audita en noc_audit_log.';

revoke all on function public.admin_set_auto_charge_pause(uuid, boolean, text, date) from public, anon;
grant execute on function public.admin_set_auto_charge_pause(uuid, boolean, text, date) to authenticated;

-- ---------------------------------------------------------------------------
-- 2) admin_get_business_billing — igual que 0043 + pausa del cobro.
-- ---------------------------------------------------------------------------
create or replace function public.admin_get_business_billing(
  p_business_id uuid
) returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_result jsonb;
  v_today  date := (now() at time zone 'America/Santo_Domingo')::date;
begin
  if not public.is_platform_operator() then
    raise exception 'No autorizado' using errcode = '42501';
  end if;

  select jsonb_build_object(
    'membership_id',          m.id,
    'business_id',            m.business_id,
    'billing_status',         m.billing_status,
    'plan_code',              p.code,
    'plan_name',              p.name,
    'price_cents_monthly',    p.price_cents_monthly,
    'currency_code',          p.currency_code,
    'trial_ends_at',          m.trial_ends_at,
    'current_period_start',   m.current_period_start,
    'current_period_end',     m.current_period_end,
    'next_billing_date',      m.next_billing_date,
    'current_attempt_number', m.current_attempt_number,
    'consent_granted_at',     m.consent_granted_at,
    'suspended_at',           m.suspended_at,
    'cancelled_at',           m.cancelled_at,
    'cancellation_reason',    m.cancellation_reason,
    'auto_charge_paused_at',  m.auto_charge_paused_at,
    'auto_charge_pause_reason', case
      when m.auto_charge_paused_at is null then null
      else (
        select l.payload->>'reason'
          from public.noc_audit_log l
         where l.target_id = m.id
           and l.action = 'subscription.auto_charge_paused'
         order by l.created_at desc
         limit 1
      )
    end,
    'price_override_cents',   m.price_override_cents,
    'price_override_ends_on', m.price_override_ends_on,
    'price_override_plan_code', (
      select op.code from public.plans op where op.id = m.price_override_plan_id
    ),
    'price_override_applies',
      public.subscription_price_override_cents(
        m.id, coalesce(m.next_billing_date, v_today)
      ) is not null,
    'effective_price_cents',
      public.subscription_effective_price_cents(
        m.id, coalesce(m.next_billing_date, v_today)
      ),
    'price_override_reason', case
      when m.price_override_cents is null then null
      else (
        select l.payload->>'reason'
          from public.noc_audit_log l
         where l.target_id = m.id
           and l.action = 'subscription.price_override_set'
         order by l.created_at desc
         limit 1
      )
    end,
    'price_override_set_at', case
      when m.price_override_cents is null then null
      else (
        select l.created_at
          from public.noc_audit_log l
         where l.target_id = m.id
           and l.action = 'subscription.price_override_set'
         order by l.created_at desc
         limit 1
      )
    end,
    'card', (
      select jsonb_build_object(
        'brand',      pm.data_vault_brand,
        'masked',     pm.card_number_masked,
        'status',     pm.status,
        'expiration', pm.data_vault_expiration
      )
      from public.azul_payment_methods pm
      where pm.business_id = m.business_id
        and pm.is_default = true
      limit 1
    ),
    'last_charge', (
      select jsonb_build_object(
        'status',           c.status,
        'amount_cents',     c.amount_cents,
        'attempted_at',     c.attempted_at,
        'response_message', c.response_message
      )
      from public.azul_charges c
      where c.membership_id = m.id
      order by c.attempted_at desc nulls last
      limit 1
    )
  )
  into v_result
  from public.memberships m
  left join public.plans p on p.id = m.plan_id
  where m.business_id = p_business_id
    and m.is_billing_anchor = true
  limit 1;

  return v_result;
end;
$$;

comment on function public.admin_get_business_billing(uuid) is
  'Estado de suscripción/cobro automático (Azul) del negocio: membresía ancla + plan + precio especial/efectivo + pausa del cobro + tarjeta default + último cobro. Solo operadores (0039, 0043, 0055).';

grant execute on function public.admin_get_business_billing(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 3) admin_billing_matrix — igual que 0043 + auto_charge_paused_at.
-- ---------------------------------------------------------------------------
create or replace function public.admin_billing_matrix(
  p_months int  default 6,
  p_env    text default null
) returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_months int  := greatest(1, least(coalesce(p_months, 6), 24));
  v_today  date := (now() at time zone 'America/Santo_Domingo')::date;
  v_first  date := (date_trunc('month', v_today)
                     - make_interval(months => v_months - 1))::date;
  v_last   date := date_trunc('month', v_today)::date;
  v_result jsonb;
begin
  if not public.is_platform_operator() then
    raise exception 'No autorizado' using errcode = '42501';
  end if;

  if p_env is not null and p_env not in ('production', 'sandbox') then
    raise exception 'Entorno inválido: %', p_env using errcode = '22023';
  end if;

  with months as (
    select gs::date as period_start
      from generate_series(v_first::timestamp, v_last::timestamp, interval '1 month') gs
  ),
  biz as (
    select b.id, b.business_name, b.domain, b.environment, b.status
      from public.businesses b
     where (p_env is null or b.environment = p_env)
  ),
  anchor as (
    select distinct on (m.business_id)
           m.business_id,
           m.id as membership_id,
           m.is_billing_anchor,
           m.billing_status,
           m.plan_type,
           m.plan_id,
           m.trial_ends_at,
           m.next_billing_date,
           m.current_period_start,
           m.current_period_end,
           m.current_attempt_number,
           m.consent_granted_at,
           m.suspended_at,
           m.cancelled_at,
           m.auto_charge_paused_at
      from public.memberships m
     order by m.business_id,
              m.is_billing_anchor desc nulls last,
              (m.role = 'owner') desc,
              m.created_at desc
  )
  select coalesce(jsonb_agg(row_json order by business_name), '[]'::jsonb)
    into v_result
  from (
    select
      bz.business_name,
      jsonb_build_object(
        'business_id',            bz.id,
        'business_name',          bz.business_name,
        'domain',                 bz.domain,
        'environment',            bz.environment,
        'business_status',        bz.status,
        'membership_id',          a.membership_id,
        'is_billing_anchor',      coalesce(a.is_billing_anchor, false),
        'billing_status',         a.billing_status,
        'plan_type',              a.plan_type,
        'plan_code',              p.code,
        'plan_name',              p.name,
        'currency_code',          p.currency_code,
        -- Tarifa que se le va a cobrar en su próximo cobro: precio especial si
        -- tiene uno vigente; si no, catálogo de planes; si la membresía es
        -- legacy (sin plan_id), tabla de tarifas.
        'monthly_fee',            coalesce(
                                    public.subscription_effective_price_cents(
                                      a.membership_id,
                                      coalesce(a.next_billing_date, v_today)
                                    ) / 100.0,
                                    p.price_cents_monthly / 100.0,
                                    public.plan_monthly_fee(a.plan_type)
                                  ),
        'list_monthly_fee',       coalesce(
                                    p.price_cents_monthly / 100.0,
                                    public.plan_monthly_fee(a.plan_type)
                                  ),
        'has_price_override',     public.subscription_price_override_cents(
                                    a.membership_id,
                                    coalesce(a.next_billing_date, v_today)
                                  ) is not null,
        'trial_ends_at',          a.trial_ends_at,
        'next_billing_date',      a.next_billing_date,
        'current_period_start',   a.current_period_start,
        'current_period_end',     a.current_period_end,
        'current_attempt_number', coalesce(a.current_attempt_number, 0),
        'consent_granted_at',     a.consent_granted_at,
        'suspended_at',           a.suspended_at,
        'cancelled_at',           a.cancelled_at,
        'auto_charge_paused_at',  a.auto_charge_paused_at,
        'cards_count', (
          select count(*)
            from public.azul_payment_methods pm
           where pm.business_id = bz.id
        ),
        'card', (
          select jsonb_build_object(
                   'brand',      pm.data_vault_brand,
                   'masked',     pm.card_number_masked,
                   'status',     pm.status,
                   'expiration', pm.data_vault_expiration
                 )
            from public.azul_payment_methods pm
           where pm.business_id = bz.id
             and pm.is_default = true
           limit 1
        ),
        'last_charge', (
          select jsonb_build_object(
                   'status',           c.status,
                   'amount_cents',     c.amount_cents,
                   'attempted_at',     c.attempted_at,
                   'response_message', c.response_message
                 )
            from public.azul_charges c
           where c.membership_id = a.membership_id
           order by c.attempted_at desc nulls last
           limit 1
        ),
        'months', (
          select jsonb_agg(
                   jsonb_build_object(
                     'period_start',   mo.period_start,
                     'invoice_id',     i.id,
                     'invoice_number', i.invoice_number,
                     'status',         coalesce(i.status, 'none'),
                     'total',          i.total,
                     'due_date',       i.due_date,
                     'paid_at',        i.paid_at,
                     'payment_method', i.payment_method
                   )
                   order by mo.period_start
                 )
            from months mo
            left join lateral (
              select mi.*
                from public.membership_invoices mi
               where mi.business_id = bz.id
                 and mi.period_start >= mo.period_start
                 and mi.period_start <  (mo.period_start + interval '1 month')
               order by (mi.status = 'paid') desc, mi.issue_date desc
               limit 1
            ) i on true
        )
      ) as row_json
      from biz bz
      left join anchor a on a.business_id = bz.id
      left join public.plans p on p.id = a.plan_id
  ) t;

  return v_result;
end;
$$;

comment on function public.admin_billing_matrix(int, text) is
  'Matriz de facturación negocio × mes: suscripción ancla, precio efectivo (con precio especial), tarjeta default, último cobro y estado de la factura de cada uno de los últimos N meses. Solo operadores.';

grant execute on function public.admin_billing_matrix(int, text) to authenticated;

commit;

notify pgrst, 'reload schema';
