import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme/app_colors.dart';
import '../../core/io/web_file_picker.dart';
import '../../domain/models/ecf_onboarding.dart';

/// Diálogos del alta e-CF (ver `ecf_onboarding_section.dart`). Capturan datos
/// y muestran los accesos recibidos; las reglas las valida el servidor.

const ecfTypeLabels = <String, String>{
  'E31': 'E31 · Crédito fiscal',
  'E32': 'E32 · Consumo',
  'E33': 'E33 · Nota de débito',
  'E34': 'E34 · Nota de crédito',
  'E41': 'E41 · Compras',
  'E43': 'E43 · Gastos menores',
  'E44': 'E44 · Regímenes especiales',
  'E45': 'E45 · Gubernamental',
};

// ---------------------------------------------------------------------------
// Datos del contribuyente
// ---------------------------------------------------------------------------

class EcfTaxpayerDialog extends StatefulWidget {
  const EcfTaxpayerDialog({
    required this.initial,
    required this.rncLocked,
    super.key,
  });

  final EcfTaxpayerDraft initial;

  /// Con la empresa ya vinculada en Alanube el RNC no se cambia.
  final bool rncLocked;

  @override
  State<EcfTaxpayerDialog> createState() => _EcfTaxpayerDialogState();
}

class _EcfTaxpayerDialogState extends State<EcfTaxpayerDialog> {
  late final _rnc = TextEditingController(text: widget.initial.rnc ?? '');
  late final _legal = TextEditingController(text: widget.initial.legalName ?? '');
  late final _trade = TextEditingController(text: widget.initial.tradeName ?? '');
  late final _address =
      TextEditingController(text: widget.initial.fiscalAddress ?? '');
  late final _province =
      TextEditingController(text: widget.initial.province ?? '');
  late final _municipality =
      TextEditingController(text: widget.initial.municipality ?? '');
  late final _email = TextEditingController(text: widget.initial.email ?? '');
  String? _error;

  @override
  void dispose() {
    for (final c in [_rnc, _legal, _trade, _address, _province, _municipality, _email]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _clean(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty ? null : t;
  }

  void _submit() {
    final digits = _rnc.text.replaceAll(RegExp(r'\D'), '');
    if (digits.isNotEmpty && digits.length != 9 && digits.length != 11) {
      setState(() => _error = 'El RNC debe tener 9 dígitos (u 11 si es cédula).');
      return;
    }
    Navigator.pop(
      context,
      EcfTaxpayerDraft(
        rnc: digits.isEmpty ? null : digits,
        legalName: _clean(_legal),
        tradeName: _clean(_trade),
        fiscalAddress: _clean(_address),
        province: _clean(_province),
        municipality: _clean(_municipality),
        email: _clean(_email),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Datos del contribuyente'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const EcfNote(
                color: AppColors.mutedForeground,
                text: 'Cópialos tal como aparecen en la DGII (consulta de RNC o '
                    'la autorización de secuencias), no como el cliente llama '
                    'a su negocio.',
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _rnc,
                enabled: !widget.rncLocked,
                autofocus: !widget.rncLocked,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'RNC',
                  helperText: widget.rncLocked
                      ? 'La empresa ya está vinculada en Alanube con este RNC.'
                      : null,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _legal,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Razón social'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _trade,
                decoration: const InputDecoration(
                  labelText: 'Nombre comercial (opcional)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _address,
                maxLength: 100,
                decoration: const InputDecoration(
                  labelText: 'Dirección fiscal',
                  helperText: 'La registrada en la DGII. Puede no ser la del local.',
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _province,
                      decoration: const InputDecoration(labelText: 'Provincia'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _municipality,
                      decoration: const InputDecoration(labelText: 'Municipio'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'Correo'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                EcfNote(color: AppColors.destructive, text: _error!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Guardar')),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Dirección del local
// ---------------------------------------------------------------------------

/// Dirección del local (`businesses.address`). Devuelve el texto limpio o null
/// si se cancela. El servidor valida igual (5 a 100 caracteres).
class EcfBusinessAddressDialog extends StatefulWidget {
  const EcfBusinessAddressDialog({
    required this.businessName,
    this.current,
    this.suggestions = const [],
    super.key,
  });

  final String businessName;
  final String? current;

  /// Otras direcciones conocidas (fiscal, la de Alanube) para usar con un toque.
  final List<String> suggestions;

  static const maxLength = 100;

  /// Espacios y saltos de línea colapsados.
  static String clean(String raw) =>
      raw.replaceAll(RegExp(r'[\u0000-\u001f\u007f]+'), ' ').trim().replaceAll(RegExp(r'\s+'), ' ');

  /// Motivo por el que [raw] no sirve, o null.
  static String? problem(String raw) {
    final v = clean(raw);
    if (v.isEmpty) return 'Escribe la dirección del local.';
    if (v.length < 5) return 'La dirección es demasiado corta.';
    if (v.length > maxLength) return 'Máximo $maxLength caracteres (Alanube recorta el resto).';
    return null;
  }

  @override
  State<EcfBusinessAddressDialog> createState() => _EcfBusinessAddressDialogState();
}

class _EcfBusinessAddressDialogState extends State<EcfBusinessAddressDialog> {
  late final _address = TextEditingController(
    text: (widget.current ?? '').trim().isNotEmpty
        ? widget.current!.trim()
        : (widget.suggestions.isEmpty ? '' : widget.suggestions.first),
  );
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  void _submit() {
    final problem = EcfBusinessAddressDialog.problem(_address.text);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    Navigator.pop(context, EcfBusinessAddressDialog.clean(_address.text));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Dirección del local'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EcfNote(
                color: AppColors.mutedForeground,
                text: 'Es la dirección de ${widget.businessName}: va como dirección '
                    'del emisor en cada comprobante electrónico y sale en el '
                    'ticket de la POS. Sin ella no se puede emitir.',
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _address,
                autofocus: true,
                maxLength: EcfBusinessAddressDialog.maxLength,
                maxLines: 2,
                minLines: 1,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onSubmitted: (_) => _submit(),
                decoration: const InputDecoration(labelText: 'Dirección'),
              ),
              if (widget.suggestions.isNotEmpty) ...[
                const SizedBox(height: 6),
                const Text(
                  'Usar una que ya está registrada:',
                  style: TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in widget.suggestions)
                      ActionChip(
                        label: Text(s, style: const TextStyle(fontSize: 12)),
                        onPressed: () => setState(() {
                          _address.text = s;
                          _error = null;
                        }),
                      ),
                  ],
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                EcfNote(color: AppColors.destructive, text: _error!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Guardar')),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Acceso recibido para la Oficina Virtual
// ---------------------------------------------------------------------------

class EcfOfvCredentialsDialog extends StatefulWidget {
  const EcfOfvCredentialsDialog({required this.credentials, super.key});

  final EcfOfvCredentials credentials;

  @override
  State<EcfOfvCredentialsDialog> createState() => _EcfOfvCredentialsDialogState();
}

class _EcfOfvCredentialsDialogState extends State<EcfOfvCredentialsDialog> {
  bool _visible = true;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Acceso a la Oficina Virtual'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EcfLine('Usuario OFV', widget.credentials.ofvUser ?? '—'),
              const SizedBox(height: 12),
              const Text(
                'Contraseña OFV',
                style: TextStyle(fontSize: 12, color: AppColors.mutedForeground),
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SelectableText(
                      _visible ? widget.credentials.ofvPassword : '••••••••',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    tooltip: _visible ? 'Ocultar contraseña OFV' : 'Mostrar contraseña OFV',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _visible = !_visible),
                    icon: Icon(
                      _visible ? HugeIcons.strokeRoundedViewOff : HugeIcons.strokeRoundedView,
                      size: 16,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copiar contraseña OFV',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Clipboard.setData(
                      ClipboardData(text: widget.credentials.ofvPassword),
                    ),
                    icon: const Icon(HugeIcons.strokeRoundedCopy01, size: 16),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Alta con certificado
// ---------------------------------------------------------------------------

class EcfCertificateInput {
  const EcfCertificateInput({
    required this.filename,
    required this.bytes,
    required this.password,
  });

  const EcfCertificateInput.stored()
      : filename = null,
        bytes = null,
        password = null;

  final String? filename;
  final Uint8List? bytes;
  final String? password;

  bool get usesStoredCertificate => bytes == null;
}

class _CertificateSourceSelector extends StatelessWidget {
  const _CertificateSourceSelector({
    required this.filename,
    required this.useSaved,
    required this.onChanged,
  });

  final String filename;
  final bool useSaved;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<bool>(
          initialValue: useSaved,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Certificado'),
          items: const [
            DropdownMenuItem(value: true, child: Text('Usar certificado de la solicitud')),
            DropdownMenuItem(value: false, child: Text('Subir otro certificado')),
          ],
          onChanged: (value) {
            if (value != null) onChanged(value);
          },
        ),
        if (useSaved) ...[
          const SizedBox(height: 10),
          EcfLine('Archivo', filename),
        ],
        const SizedBox(height: 10),
      ],
    );
  }
}

class EcfCertificateDialog extends StatefulWidget {
  const EcfCertificateDialog({
    required this.draft,
    required this.isProduction,
    this.savedCertificateFilename,
    super.key,
  });

  final EcfTaxpayerDraft draft;
  final bool isProduction;
  final String? savedCertificateFilename;

  @override
  State<EcfCertificateDialog> createState() => _EcfCertificateDialogState();
}

class _EcfCertificateDialogState extends State<EcfCertificateDialog> {
  final _password = TextEditingController();
  late bool _useSaved = widget.savedCertificateFilename != null;
  PickedImage? _file;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final picked = await pickFileFromWeb(
        accept: '.p12,.pfx,application/x-pkcs12',
        maxBytes: 100 * 1024,
      );
      if (picked == null || !mounted) return;
      final ext = picked.extension;
      if (ext != 'p12' && ext != 'pfx') {
        setState(() => _error = 'El certificado tiene que ser .p12 o .pfx.');
        return;
      }
      setState(() {
        _file = picked;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final ready = _useSaved || (_file != null && _password.text.isNotEmpty);
    return AlertDialog(
      title: const Text('Dar de alta en Alanube'),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EcfNote(
                color: widget.isProduction ? AppColors.warning : AppColors.mutedForeground,
                text: '${widget.isProduction ? 'Esto crea la empresa en Alanube PRODUCCIÓN' : 'Esto crea la empresa en Alanube (sandbox)'} '
                    'dentro de la cuenta de MangoPOS con el certificado del contribuyente.',
              ),
              const SizedBox(height: 14),
              EcfLine('Razón social', d.legalName ?? '—'),
              EcfLine('RNC', d.rnc ?? '—'),
              EcfLine('Dirección fiscal', d.fiscalAddress ?? '—'),
              if (d.email != null) EcfLine('Correo', d.email!),
              const SizedBox(height: 14),
              if (widget.savedCertificateFilename != null)
                _CertificateSourceSelector(
                  filename: widget.savedCertificateFilename!,
                  useSaved: _useSaved,
                  onChanged: (value) => setState(() {
                    _useSaved = value;
                    _error = null;
                  }),
                ),
              if (!_useSaved) ...[
                OutlinedButton.icon(
                  onPressed: _pick,
                  icon: const Icon(HugeIcons.strokeRoundedFileUpload, size: 15),
                  label: Text(_file == null ? 'Elegir certificado (.p12)' : _file!.filename),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _password,
                  obscureText: _obscure,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Contraseña del certificado',
                    suffixIcon: IconButton(
                      tooltip: _obscure ? 'Mostrar' : 'Ocultar',
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(
                        _obscure ? HugeIcons.strokeRoundedView : HugeIcons.strokeRoundedViewOff,
                        size: 16,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              const Text(
                'El certificado tiene que estar a nombre del contribuyente o de '
                'su representante autorizado ante la DGII. El de MangoPOS no sirve.',
                style: TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                EcfNote(color: AppColors.destructive, text: _error!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: !ready
              ? null
              : () => Navigator.pop(
                    context,
                    _useSaved ? const EcfCertificateInput.stored() : EcfCertificateInput(
                      filename: _file!.filename,
                      bytes: _file!.bytes,
                      password: _password.text,
                    ),
                  ),
          child: const Text('Dar de alta'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Buscar / vincular empresa existente
// ---------------------------------------------------------------------------

class EcfFindCompanyDialog extends StatefulWidget {
  const EcfFindCompanyDialog({
    required this.owner,
    required this.rnc,
    required this.matches,
    this.searchError,
    super.key,
  });

  final EcfOwner owner;
  final String? rnc;
  final List<EcfCompany> matches;
  final String? searchError;

  @override
  State<EcfFindCompanyDialog> createState() => _EcfFindCompanyDialogState();
}

class _EcfFindCompanyDialogState extends State<EcfFindCompanyDialog> {
  final _manualId = TextEditingController();

  @override
  void dispose() {
    _manualId.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final df = DateFormat('d MMM yyyy', 'es');
    return AlertDialog(
      title: const Text('Empresa existente en Alanube'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.searchError != null)
                EcfNote(color: AppColors.destructive, text: widget.searchError!)
              else if (widget.matches.isEmpty)
                EcfNote(
                  color: AppColors.mutedForeground,
                  text: 'No hay empresas con RNC ${widget.rnc ?? '—'} en la cuenta '
                      'de Alanube. Dala de alta con su certificado.',
                ),
              for (final c in widget.matches) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    border: Border.all(color: AppColors.border),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        c.name ?? '(sin nombre)',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                      ),
                      const SizedBox(height: 4),
                      EcfLine('RNC', c.identification ?? '—'),
                      EcfLine('ID', c.id),
                      EcfLine(
                        'Certificado',
                        c.hasCertificate
                            ? '${c.certificateName}'
                                '${c.certificateEndDate != null ? ' · vence ${df.format(c.certificateEndDate!)}' : ''}'
                            : 'Sin certificado',
                      ),
                      if (c.sharedWith.isNotEmpty && !c.takenByOtherThan(widget.owner)) ...[
                        const SizedBox(height: 8),
                        EcfNote(
                          color: AppColors.mutedForeground,
                          text: 'También la usa ${c.sharedWith.join(', ')} (mismo RNC). '
                              'Las sucursales comparten la empresa; cada una necesita '
                              'su propio rango de e-NCF.',
                        ),
                      ],
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerRight,
                        child: c.takenByOtherThan(widget.owner)
                            ? Text(
                                c.assignedToExternalRequestId != null
                                    ? 'Ya la usa una solicitud de otra app'
                                    : 'Ya la usa un negocio de MangoPOS',
                                style: TextStyle(fontSize: 12, color: AppColors.destructive),
                              )
                            : FilledButton(
                                onPressed: () => Navigator.pop(context, c.id),
                                child: const Text('Vincular'),
                              ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              const Text(
                '¿Tienes el ID de la empresa (portal de Alanube)?',
                style: TextStyle(fontSize: 12, color: AppColors.mutedForeground),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _manualId,
                      decoration: const InputDecoration(
                        labelText: 'ID de Alanube',
                        hintText: '01M11V7B6J4X6FQ5SRAFPVPATV',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () {
                      final id = _manualId.text.trim();
                      if (id.isNotEmpty) Navigator.pop(context, id);
                    },
                    child: const Text('Vincular'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Se verifica que el RNC de esa empresa sea el de este negocio antes de vincular.',
                style: TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Secuencia e-NCF
// ---------------------------------------------------------------------------

class EcfSequenceInput {
  const EcfSequenceInput({
    required this.ncfType,
    required this.rangeStart,
    required this.rangeEnd,
    this.expirationDate,
    this.authorizationNumber,
    this.lastUsed,
  });

  final String ncfType;
  final int rangeStart;
  final int rangeEnd;
  final DateTime? expirationDate;
  final String? authorizationNumber;
  final int? lastUsed;
}

class EcfSequenceDialog extends StatefulWidget {
  const EcfSequenceDialog({this.existing, this.takenTypes = const {}, super.key});

  /// Si viene, se corrige esa secuencia (el tipo no cambia).
  final EcfSequence? existing;

  /// Tipos ya cargados: al agregar se sugiere el primero que falte.
  final Set<String> takenTypes;

  @override
  State<EcfSequenceDialog> createState() => _EcfSequenceDialogState();
}

class _EcfSequenceDialogState extends State<EcfSequenceDialog> {
  late String _type = widget.existing?.ncfType ??
      ecfTypeLabels.keys.firstWhere(
        (t) => !widget.takenTypes.contains(t),
        orElse: () => 'E32',
      );
  late final _start =
      TextEditingController(text: '${widget.existing?.rangeStart ?? 1}');
  late final _end = TextEditingController(
    text: widget.existing == null ? '' : '${widget.existing!.rangeEnd}',
  );
  late final _auth =
      TextEditingController(text: widget.existing?.authorization ?? '');
  final _lastUsed = TextEditingController();
  late DateTime? _expiration = widget.existing?.expirationDate;
  String? _error;

  bool get _requiresExpiration =>
      EcfSequence.typesRequiringExpiration.contains(_type);

  @override
  void dispose() {
    for (final c in [_start, _end, _auth, _lastUsed]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // Una secuencia ya vencida trae una fecha anterior a `firstDate`, y
    // showDatePicker revienta si la inicial queda fuera del rango.
    final current = _expiration;
    final picked = await showDatePicker(
      context: context,
      initialDate: current == null
          ? DateTime(now.year + 1, 12, 31)
          : current.isBefore(today)
              ? today
              : current,
      firstDate: today,
      lastDate: DateTime(now.year + 10),
    );
    if (picked != null) setState(() => _expiration = picked);
  }

  void _submit() {
    final start = int.tryParse(_start.text.trim());
    final end = int.tryParse(_end.text.trim());
    final lastRaw = _lastUsed.text.trim();
    final last = lastRaw.isEmpty ? null : int.tryParse(lastRaw);
    String? error;
    if (start == null || start < 1) {
      error = 'El rango tiene que empezar en 1 o más.';
    } else if (end == null || end < start) {
      error = 'El fin del rango tiene que ser mayor o igual al inicio.';
    } else if (_requiresExpiration && _expiration == null) {
      error = '$_type exige la fecha de vencimiento de la autorización '
          '(sin ella la DGII rechaza con el código 145).';
    } else if (lastRaw.isNotEmpty && (last == null || last < 0 || last > end)) {
      error = 'El último número usado no es válido.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final auth = _auth.text.trim();
    Navigator.pop(
      context,
      EcfSequenceInput(
        ncfType: _type,
        rangeStart: start!,
        rangeEnd: end!,
        expirationDate: _expiration,
        authorizationNumber: auth.isEmpty ? null : auth,
        lastUsed: last,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final df = DateFormat('d MMM yyyy', 'es');
    final editing = widget.existing != null;
    return AlertDialog(
      title: Text(editing ? 'Corregir secuencia ${widget.existing!.ncfType}' : 'Cargar secuencia e-NCF'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const EcfNote(
                color: AppColors.mutedForeground,
                text: 'Cópiala del PDF de autorización de la DGII. No cargues '
                    'rangos de palabra: a Tropella se le cargó E31 hasta 1000 '
                    'y la DGII solo autorizó 100.',
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: const InputDecoration(labelText: 'Tipo'),
                items: [
                  for (final e in ecfTypeLabels.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: editing ? null : (v) => setState(() => _type = v ?? _type),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _start,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Desde'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _end,
                      autofocus: !editing,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Hasta'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _expiration != null
                          ? 'Vence: ${df.format(_expiration!)}'
                          : _requiresExpiration
                              ? 'Vence: falta (obligatoria)'
                              : 'Vence: N/A',
                      style: TextStyle(
                        fontSize: 13,
                        color: _expiration == null && _requiresExpiration
                            ? AppColors.destructive
                            : AppColors.foreground,
                      ),
                    ),
                  ),
                  if (_expiration != null && !_requiresExpiration)
                    TextButton(
                      onPressed: () => setState(() => _expiration = null),
                      child: const Text('Quitar'),
                    ),
                  OutlinedButton(
                    onPressed: _pickDate,
                    child: const Text('Elegir fecha'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _auth,
                decoration: const InputDecoration(
                  labelText: 'Número de autorización (opcional)',
                  hintText: '6005460440',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _lastUsed,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'Último número ya usado (opcional)',
                  helperText: editing
                      ? 'Hoy va en ${widget.existing!.currentNumber}. Solo se puede adelantar.'
                      : 'Si ya se gastaron números fuera del sistema (rechazos, otro software).',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                EcfNote(color: AppColors.destructive, text: _error!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Guardar')),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Repartir una autorización entre sucursales del mismo RNC
// ---------------------------------------------------------------------------

class EcfSplitInput {
  const EcfSplitInput({
    required this.ncfType,
    required this.rangeStart,
    required this.rangeEnd,
    required this.allocations,
    this.expirationDate,
    this.authorizationNumber,
  });

  final String ncfType;
  final int rangeStart;
  final int rangeEnd;
  final DateTime? expirationDate;
  final String? authorizationNumber;

  /// En el orden de la lista: la primera recibe el principio del rango.
  final List<({String businessId, int quantity})> allocations;
}

/// «E32 repartido: Agora 10001–14000 · Centro 14001–17000 · 40 sin asignar.»
String ecfSplitSummary(String type, EcfSplitResult r) {
  if (r.created.isEmpty && r.skipped.isNotEmpty) return '$type: ese reparto ya estaba hecho.';
  final parts = [for (final c in r.created) '${c.name} ${c.start}–${c.end}'];
  return '$type repartido: ${parts.join(' · ')}'
      '${r.unassigned > 0 ? ' · ${r.unassigned} sin asignar' : ''}.';
}

/// La DGII autoriza por RNC: el rango nuevo se reparte entre las sucursales y
/// a cada una le queda un tramo en cola, que la caja usa sola cuando se le
/// acaba el actual (mangospos 20261116_0007).
class EcfSplitAuthorizationDialog extends StatefulWidget {
  const EcfSplitAuthorizationDialog({required this.overview, this.initialType = 'E32', super.key});

  final EcfAuthorizationOverview overview;
  final String initialType;

  @override
  State<EcfSplitAuthorizationDialog> createState() => _EcfSplitAuthorizationDialogState();
}

class _EcfSplitAuthorizationDialogState extends State<EcfSplitAuthorizationDialog> {
  late String _type = ecfTypeLabels.containsKey(widget.initialType) ? widget.initialType : 'E32';
  final _start = TextEditingController();
  final _end = TextEditingController();
  final _auth = TextEditingController();
  late final List<TextEditingController> _qty = [
    for (final _ in widget.overview.branches) TextEditingController(),
  ];
  DateTime? _expiration;
  bool _startTouched = false;
  bool _qtyTouched = false;
  String? _error;

  List<EcfBranchSequences> get _branches => widget.overview.branches;

  bool get _requiresExpiration => EcfSequence.typesRequiringExpiration.contains(_type);

  int? get _from => int.tryParse(_start.text.trim());
  int? get _to => int.tryParse(_end.text.trim());

  int get _total {
    final a = _from, b = _to;
    return a == null || b == null || b < a ? 0 : b - a + 1;
  }

  List<int> get _quantities => [for (final c in _qty) int.tryParse(c.text.trim()) ?? 0];

  @override
  void initState() {
    super.initState();
    _suggestStart();
  }

  @override
  void dispose() {
    for (final c in [_start, _end, _auth, ..._qty]) {
      c.dispose();
    }
    super.dispose();
  }

  void _suggestStart() {
    if (_startTouched) return;
    final s = widget.overview.suggestedStart(_type);
    _start.text = s == null ? '' : '$s';
  }

  /// Según lo que emitió cada sucursal activa en 30 días; las inactivas, 0.
  void _propose() {
    final active = [for (final b in _branches) b.isActive];
    final weights = [
      for (var i = 0; i < _branches.length; i++)
        if (active[i]) _branches[i].usageOf(_type),
    ];
    final proposal = proposeEcfSplit(_total, weights);
    var k = 0;
    for (var i = 0; i < _branches.length; i++) {
      _qty[i].text = active[i] ? '${proposal[k++]}' : '0';
    }
    _qtyTouched = false;
  }

  void _onRangeChanged() {
    setState(() {
      if (!_qtyTouched) _propose();
      _error = null;
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final current = _expiration;
    final picked = await showDatePicker(
      context: context,
      initialDate: current == null
          ? DateTime(now.year + 1, 12, 31)
          : current.isBefore(today)
              ? today
              : current,
      firstDate: today,
      lastDate: DateTime(now.year + 10),
    );
    if (picked != null) setState(() => _expiration = picked);
  }

  void _submit() {
    final from = _from, to = _to;
    final qty = _quantities;
    final sum = qty.fold<int>(0, (t, q) => t + q);
    String? error;
    if (from == null || from < 1) {
      error = 'El rango tiene que empezar en 1 o más.';
    } else if (to == null || to < from) {
      error = 'El «hasta» tiene que ser mayor o igual al «desde».';
    } else if (_requiresExpiration && _expiration == null) {
      error = '$_type exige la fecha de vencimiento de la autorización '
          '(sin ella la DGII rechaza con el código 145).';
    } else if (sum == 0) {
      error = 'Ponle números a por lo menos una sucursal.';
    } else if (sum > _total) {
      error = 'El reparto suma $sum y el rango tiene $_total números.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final auth = _auth.text.trim();
    Navigator.pop(
      context,
      EcfSplitInput(
        ncfType: _type,
        rangeStart: from!,
        rangeEnd: to!,
        expirationDate: _expiration,
        authorizationNumber: auth.isEmpty ? null : auth,
        allocations: [
          for (var i = 0; i < _branches.length; i++)
            (businessId: _branches[i].businessId, quantity: qty[i]),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final df = DateFormat('d MMM yyyy', 'es');
    final nf = NumberFormat.decimalPattern('es');
    if (widget.overview.rnc == null || _branches.isEmpty) {
      return AlertDialog(
        title: const Text('Repartir autorización'),
        content: const Text('El negocio no tiene RNC en su configuración fiscal.'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar'))],
      );
    }
    final qty = _quantities;
    final ranges = _from == null ? <({int start, int end})?>[] : ecfSplitRanges(_from!, qty);
    final sum = qty.fold<int>(0, (t, q) => t + q);
    final left = _total - sum;
    return AlertDialog(
      title: Text('Repartir autorización · RNC ${widget.overview.rnc}'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EcfNote(
                color: AppColors.mutedForeground,
                text: _branches.length > 1
                    ? 'Copia el rango del PDF de la DGII. Cada sucursal recibe su tramo, '
                        'en cola: la caja lo usa sola cuando se le acaba el actual.'
                    : 'Copia el rango del PDF de la DGII. Queda en cola: la caja lo usa '
                        'sola cuando se acaba el actual.',
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: const InputDecoration(labelText: 'Tipo'),
                items: [
                  for (final e in ecfTypeLabels.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  _type = v;
                  _suggestStart();
                  _onRangeChanged();
                },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('split-from'),
                      controller: _start,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: 'Desde',
                        helperText: widget.overview.suggestedStart(_type) == null
                            ? null
                            : 'Lo último autorizado llega a '
                                '${widget.overview.maxAuthorized[_type]}',
                      ),
                      onChanged: (_) {
                        _startTouched = true;
                        _onRangeChanged();
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      key: const Key('split-to'),
                      controller: _end,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Hasta'),
                      onChanged: (_) => _onRangeChanged(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _expiration != null
                          ? 'Vence: ${df.format(_expiration!)}'
                          : _requiresExpiration
                              ? 'Vence: falta (obligatoria)'
                              : 'Vence: N/A',
                      style: TextStyle(
                        fontSize: 13,
                        color: _expiration == null && _requiresExpiration
                            ? AppColors.destructive
                            : AppColors.foreground,
                      ),
                    ),
                  ),
                  if (_expiration != null && !_requiresExpiration)
                    TextButton(
                      onPressed: () => setState(() => _expiration = null),
                      child: const Text('Quitar'),
                    ),
                  OutlinedButton(onPressed: _pickDate, child: const Text('Elegir fecha')),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _auth,
                decoration: const InputDecoration(labelText: 'Número de autorización (opcional)'),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Expanded(
                    child: Text('Reparto', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  ),
                  TextButton(
                    onPressed: _total == 0 ? null : () => setState(_propose),
                    child: const Text('Proponer según consumo'),
                  ),
                ],
              ),
              for (var i = 0; i < _branches.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_branches[i].name}${_branches[i].isCurrent ? ' (este)' : ''}'
                              '${_branches[i].isActive ? '' : ' · inactiva'}',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                            Text(
                              'Emitió ${nf.format(_branches[i].usageOf(_type))} en 30 días · '
                              'le quedan ${nf.format(_branches[i].remainingOf(_type))}'
                              '${_branches[i].queuedOf(_type) > 0 ? ' (+${nf.format(_branches[i].queuedOf(_type))} en cola)' : ''}',
                              style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                            ),
                            if (i < ranges.length && ranges[i] != null)
                              Text(
                                '→ $_type ${ranges[i]!.start}–${ranges[i]!.end}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 120,
                        child: TextField(
                          key: Key('split-qty-$i'),
                          controller: _qty[i],
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(labelText: 'Cantidad', isDense: true),
                          onChanged: (_) => setState(() {
                            _qtyTouched = true;
                            _error = null;
                          }),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 4),
              Text(
                'Autorizados ${nf.format(_total)} · repartidos ${nf.format(sum)}'
                '${left > 0 ? ' · sin asignar ${nf.format(left)}' : ''}',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: left < 0
                      ? AppColors.destructive
                      : left > 0
                          ? AppColors.warning
                          : AppColors.foreground,
                ),
              ),
              if (left > 0 && sum > 0)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    'Lo que quede sin asignar se puede repartir después con el rango que sobra.',
                    style: TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                EcfNote(color: AppColors.destructive, text: _error!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: _submit, child: const Text('Repartir')),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Certificación DGII
// ---------------------------------------------------------------------------

/// Abre un enlace de Alanube (XML firmado, zips del set) en otra pestaña.
Future<void> openEcfLink(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), webOnlyWindowName: '_blank');
  if (!ok && context.mounted) {
    await Clipboard.setData(ClipboardData(text: url));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo abrir: el enlace quedó copiado.')),
      );
    }
  }
}

/// Datos que pide el formulario de postulación de la OFV.
class EcfPostulationInfoDialog extends StatelessWidget {
  const EcfPostulationInfoDialog({required this.info, super.key});

  final EcfPostulationInfo info;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Datos para la postulación'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const EcfNote(
                color: AppColors.mutedForeground,
                text: 'Se copian en el formulario de postulación como emisor '
                    'electrónico de la Oficina Virtual de la DGII. Al enviarlo, la '
                    'DGII genera el XML de postulación que se firma en el paso siguiente.',
              ),
              const SizedBox(height: 14),
              const _GroupTitle('Software / proveedor'),
              _CopyLine('Tipo de software', info.softwareType),
              _CopyLine('Nombre del software', info.softwareName),
              _CopyLine('Versión', info.softwareVersion),
              _CopyLine('RNC del proveedor', info.providerRnc),
              _CopyLine('Razón social del proveedor', info.providerName),
              _CopyLine('Nombre comercial', info.providerTradeName),
              const SizedBox(height: 12),
              const _GroupTitle('URLs de la empresa'),
              if (info.companyError != null)
                EcfNote(color: AppColors.destructive, text: info.companyError!)
              else ...[
                _CopyLine('Recepción', info.receptionUrl),
                _CopyLine('Aprobación comercial', info.approvalUrl),
                _CopyLine('Autenticación', info.authenticationUrl),
              ],
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Listo'),
        ),
      ],
    );
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.mutedForeground),
      ),
    );
  }
}

class _CopyLine extends StatelessWidget {
  const _CopyLine(this.label, this.value);

  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final v = value;
    return Row(
      children: [
        Expanded(child: EcfLine(label, v ?? '—')),
        IconButton(
          tooltip: 'Copiar',
          visualDensity: VisualDensity.compact,
          onPressed: v == null ? null : () => Clipboard.setData(ClipboardData(text: v)),
          icon: const Icon(HugeIcons.strokeRoundedCopy01, size: 14),
        ),
      ],
    );
  }
}

/// Elige el XML que dio la DGII para que Alanube lo firme.
class EcfSignDocumentDialog extends StatefulWidget {
  const EcfSignDocumentDialog({required this.kind, super.key});

  final EcfSignKind kind;

  @override
  State<EcfSignDocumentDialog> createState() => _EcfSignDocumentDialogState();
}

class _EcfSignDocumentDialogState extends State<EcfSignDocumentDialog> {
  PickedImage? _file;
  String? _error;

  String get _help {
    switch (widget.kind) {
      case EcfSignKind.postulation:
        return 'La DGII lo genera al enviar la postulación en la OFV. Firmado, se '
            'sube en la misma OFV para activar el ambiente de certificación.';
      case EcfSignKind.declaration:
        return 'La DGII la entrega cuando aprueba el set de pruebas. Firmada, se '
            'sube a la OFV.';
      case EcfSignKind.roles:
        return 'Solo si la DGII lo pide al asignar los roles a Alanube. Firmado, '
            'se sube a la OFV.';
    }
  }

  Future<void> _pick() async {
    try {
      final picked = await pickFileFromWeb(
        accept: '.xml,text/xml,application/xml',
        maxBytes: 2 * 1024 * 1024,
      );
      if (picked == null || !mounted) return;
      if (picked.extension != 'xml') {
        setState(() => _error = 'Tiene que ser el archivo .xml de la DGII.');
        return;
      }
      setState(() {
        _file = picked;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Firmar ${widget.kind.label.toLowerCase()}'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            EcfNote(color: AppColors.mutedForeground, text: _help),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _pick,
              icon: const Icon(HugeIcons.strokeRoundedFileUpload, size: 15),
              label: Text(_file == null ? 'Elegir XML' : _file!.filename),
            ),
            const SizedBox(height: 8),
            const Text(
              'Se firma con el certificado que la empresa tiene cargado en Alanube.',
              style: TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              EcfNote(color: AppColors.destructive, text: _error!),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _file == null ? null : () => Navigator.pop(context, _file),
          child: const Text('Firmar'),
        ),
      ],
    );
  }
}

/// Resultado de la firma: el enlace al XML firmado para subirlo a la OFV.
class EcfSignedDocumentDialog extends StatelessWidget {
  const EcfSignedDocumentDialog({required this.kind, required this.url, super.key});

  final EcfSignKind kind;
  final String url;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('${kind.label} firmado'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const EcfNote(
              color: AppColors.primary,
              text: 'Descárgalo y súbelo a la Oficina Virtual de la DGII. Hazlo '
                  'enseguida: el enlace de Alanube puede vencer.',
            ),
            const SizedBox(height: 12),
            SelectableText(
              url,
              style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Clipboard.setData(ClipboardData(text: url)),
          child: const Text('Copiar enlace'),
        ),
        FilledButton.icon(
          onPressed: () => openEcfLink(context, url),
          icon: const Icon(HugeIcons.strokeRoundedDownload04, size: 14),
          label: const Text('Descargar'),
        ),
      ],
    );
  }
}

/// Elige el certificado recibido o un archivo .p12/.pfx del contribuyente.
class EcfSigningCertificateDialog extends StatefulWidget {
  const EcfSigningCertificateDialog({
    required this.title,
    required this.intro,
    required this.confirmLabel,
    this.savedCertificateFilename,
    this.consentLabel,
    super.key,
  });

  final String title;
  final String intro;
  final String confirmLabel;
  final String? savedCertificateFilename;

  /// Si viene, hay que marcar esta casilla para confirmar (p. ej. que el
  /// cliente autorizó guardar su certificado).
  final String? consentLabel;

  @override
  State<EcfSigningCertificateDialog> createState() =>
      _EcfSigningCertificateDialogState();
}

class _EcfSigningCertificateDialogState extends State<EcfSigningCertificateDialog> {
  final _password = TextEditingController();
  late bool _useSaved = widget.savedCertificateFilename != null;
  bool _consent = false;
  PickedImage? _file;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final picked = await pickFileFromWeb(
        accept: '.p12,.pfx,application/x-pkcs12',
        maxBytes: 100 * 1024,
      );
      if (picked == null || !mounted) return;
      final ext = picked.extension;
      if (ext != 'p12' && ext != 'pfx') {
        setState(() => _error = 'El certificado tiene que ser .p12 o .pfx.');
        return;
      }
      setState(() {
        _file = picked;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = (_useSaved || (_file != null && _password.text.isNotEmpty)) &&
        (widget.consentLabel == null || _consent);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EcfNote(color: AppColors.mutedForeground, text: widget.intro),
              const SizedBox(height: 14),
              if (widget.savedCertificateFilename != null)
                _CertificateSourceSelector(
                  filename: widget.savedCertificateFilename!,
                  useSaved: _useSaved,
                  onChanged: (value) => setState(() {
                    _useSaved = value;
                    _error = null;
                  }),
                ),
              if (!_useSaved) ...[
                OutlinedButton.icon(
                  onPressed: _pick,
                  icon: const Icon(HugeIcons.strokeRoundedFileUpload, size: 15),
                  label: Text(_file == null ? 'Elegir certificado (.p12)' : _file!.filename),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _password,
                  obscureText: _obscure,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Contraseña del certificado',
                    suffixIcon: IconButton(
                      tooltip: _obscure ? 'Mostrar' : 'Ocultar',
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(
                        _obscure ? HugeIcons.strokeRoundedView : HugeIcons.strokeRoundedViewOff,
                        size: 16,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              const Text(
                'Usa el certificado del contribuyente o de su representante autorizado ante la DGII.',
                style: TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
              ),
              if (widget.consentLabel != null) ...[
                const SizedBox(height: 8),
                CheckboxListTile(
                  value: _consent,
                  onChanged: (v) => setState(() => _consent = v ?? false),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(widget.consentLabel!, style: const TextStyle(fontSize: 12.5)),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                EcfNote(color: AppColors.destructive, text: _error!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: !ready
              ? null
              : () => Navigator.pop(
                    context,
                    _useSaved ? const EcfCertificateInput.stored() : EcfCertificateInput(
                      filename: _file!.filename,
                      bytes: _file!.bytes,
                      password: _password.text,
                    ),
                  ),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

/// Lo que cuenta el portal de la DGII en "Estado actual de las pruebas de
/// simulación", en el mismo orden.
const ecfSimulationCategories = <String, String>{
  '31': 'Comprobantes tipo 31',
  '32': 'Comprobantes tipo 32 >= 250Mil',
  '33': 'Comprobantes tipo 33',
  '34': 'Comprobantes tipo 34',
  '41': 'Comprobantes tipo 41',
  '43': 'Comprobantes tipo 43',
  '44': 'Comprobantes tipo 44',
  '45': 'Comprobantes tipo 45',
  '46': 'Comprobantes tipo 46',
  '47': 'Comprobantes tipo 47',
  '32rfce': 'Comprobantes tipo 32 RFCE',
};

/// Cuántos e-CF de cada tipo generar para la simulación: los que dice el
/// portal ("0/1 Comprobantes tipo 31"…). Arranca en 1, que es lo que pide al
/// reiniciar; el tope es lo que trae el set de datos para usar de modelo.
class EcfSimulationCountsDialog extends StatefulWidget {
  const EcfSimulationCountsDialog({required this.available, super.key});

  /// Modelos disponibles por categoría (del set de datos ya aceptado). Vacío
  /// si este negocio no lo tiene: el servidor busca el modelo y valida.
  final Map<String, int> available;

  @override
  State<EcfSimulationCountsDialog> createState() => _EcfSimulationCountsDialogState();
}

class _EcfSimulationCountsDialogState extends State<EcfSimulationCountsDialog> {
  bool get _knowsAvailable => widget.available.isNotEmpty;

  bool _offers(String key) => !_knowsAvailable || (widget.available[key] ?? 0) > 0;

  late final Map<String, TextEditingController> _fields = {
    for (final k in ecfSimulationCategories.keys) k: TextEditingController(text: _offers(k) ? '1' : '0'),
  };
  String? _error;

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final counts = <String, int>{};
    for (final e in _fields.entries) {
      final n = int.tryParse(e.value.text.trim()) ?? 0;
      final max = widget.available[e.key] ?? 0;
      if (_knowsAvailable && n > max) {
        setState(() => _error = '${ecfSimulationCategories[e.key]}: el set de datos solo trae $max para usar de modelo.');
        return;
      }
      if (n > 0) counts[e.key] = n;
    }
    if (counts.isEmpty) {
      setState(() => _error = 'Pon cuántos pide el portal de al menos un tipo.');
      return;
    }
    Navigator.pop(context, counts);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Generar la simulación'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const EcfNote(
                color: AppColors.mutedForeground,
                text: 'Copia lo que pide el portal en "Estado actual de las pruebas de '
                    'simulación" (el número de la derecha: 0/1 → 1). Se arman con el set de '
                    'datos ya aceptado, los datos del contribuyente, fecha de hoy y e-NCF '
                    'nuevos. Las notas de crédito y débito van con una factura de esta tanda.',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  for (final e in ecfSimulationCategories.entries)
                    SizedBox(
                      width: 240,
                      child: TextField(
                        key: ValueKey('sim-count-${e.key}'),
                        controller: _fields[e.key],
                        enabled: _offers(e.key),
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        decoration: InputDecoration(
                          labelText: e.value,
                          helperText: _knowsAvailable ? 'máx. ${widget.available[e.key] ?? 0}' : null,
                        ),
                      ),
                    ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                EcfNote(color: AppColors.destructive, text: _error!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Generar')),
      ],
    );
  }
}

/// Nombre de cada tipo de e-CF del set de pruebas.
const ecfTestTypeLabels = <String, String>{
  '31': 'Crédito fiscal',
  '32': 'Consumo',
  '33': 'Nota de débito',
  '34': 'Nota de crédito',
  '41': 'Compras',
  '43': 'Gastos menores',
  '44': 'Regímenes especiales',
  '45': 'Gubernamental',
  '46': 'Exportaciones',
  '47': 'Pagos al exterior',
};

/// Los comprobantes del set con lo que respondió la DGII.
class EcfTestSetDialog extends StatelessWidget {
  const EcfTestSetDialog({
    required this.testSet,
    required this.onDownload,
    this.onPrint,
    super.key,
  });

  final EcfTestSet testSet;

  /// Descarga el XML firmado de un caso (lo hace la sección: usa el repo).
  final Future<void> Function(EcfTestCase c) onDownload;

  /// Descarga la representación impresa (PDF). Solo para e-CF, no para
  /// aprobaciones comerciales.
  final Future<void> Function(EcfTestCase c)? onPrint;

  Color _statusColor(EcfTestCase c) {
    switch (c.status) {
      case 'accepted':
        return AppColors.primary;
      case 'conditional':
      case 'sent':
        return AppColors.warning;
      case 'rejected':
      case 'error':
        return AppColors.destructive;
      default:
        return AppColors.mutedForeground;
    }
  }

  @override
  Widget build(BuildContext context) {
    final money = NumberFormat('#,##0.00', 'en_US');
    final summaries = testSet.cases.where((c) => c.isSummary).toList();
    return AlertDialog(
      title: Text(testSet.filename ?? (testSet.isSimulation ? 'Simulación e-CF' : 'Set de pruebas')),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (summaries.isNotEmpty) ...[
                EcfNote(
                  color: AppColors.mutedForeground,
                  text: 'Las facturas de consumo menores de RD\$250 mil '
                      '(${summaries.map((c) => c.encf).join(', ')}) van a la DGII como '
                      'resumen. Cuando el resumen quede aceptado, descarga su XML y '
                      'súbelo en "Facturas de consumo < 250Mil" del portal de certificación.',
                ),
                const SizedBox(height: 12),
              ],
              for (final c in testSet.cases)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: AppColors.border)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${c.encf} · ${ecfTestTypeLabels[c.ecfType] ?? 'E${c.ecfType}'}'
                              '${c.isSummary ? ' · resumen' : ''}',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (c.total != null) 'RD\$${money.format(c.total)}',
                                if (c.modifies != null) 'modifica ${c.modifies}',
                                if (c.securityCode != null && c.isSummary) 'código ${c.securityCode}',
                              ].join(' · '),
                              style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                            ),
                            for (final m in c.messages)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: SelectableText(
                                  '${m.code != null ? '[${m.code}] ' : ''}${m.message}',
                                  style: TextStyle(fontSize: 11.5, height: 1.3, color: _statusColor(c)),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        c.statusLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _statusColor(c),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Descargar XML firmado',
                        visualDensity: VisualDensity.compact,
                        onPressed: c.hasXml ? () => onDownload(c) : null,
                        icon: const Icon(HugeIcons.strokeRoundedDownload04, size: 15),
                      ),
                      if (onPrint != null && !c.isApproval)
                        IconButton(
                          tooltip: 'Representación impresa (PDF)',
                          visualDensity: VisualDensity.compact,
                          onPressed: c.hasXml ? () => onPrint!(c) : null,
                          icon: const Icon(HugeIcons.strokeRoundedPdf01, size: 15),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Piezas compartidas con la sección
// ---------------------------------------------------------------------------

class EcfLine extends StatelessWidget {
  const EcfLine(this.label, this.value, {this.valueColor, super.key});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12.5, color: AppColors.mutedForeground),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: valueColor ?? AppColors.foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class EcfNote extends StatelessWidget {
  const EcfNote({required this.color, required this.text, super.key});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, height: 1.42, color: color),
      ),
    );
  }
}
