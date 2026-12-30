import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/date_format_utils.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/date_picker_field.dart';
import '../../../data/models/company_record.dart';
import '../../../data/models/party_record.dart';
import '../../../services/dsc/dsc_provider.dart';
import '../../../services/pdf/pdf_letter_builder.dart';
import '../../invoices/presentation/invoice_preview_screen.dart';
import '../../workspace/application/workspace_providers.dart';

/// Official Company Letterhead editor with rich-text formatting toolbar,
/// party recipient picker, PDF preview, manual sign/stamp export, and optional
/// eMudhra USB DSC signing.
class LettersScreen extends ConsumerStatefulWidget {
  /// Creates a [LettersScreen].
  const LettersScreen({super.key});

  @override
  ConsumerState<LettersScreen> createState() => _LettersScreenState();
}

class _LettersScreenState extends ConsumerState<LettersScreen> {
  final TextEditingController _refNoCtrl = TextEditingController();
  final TextEditingController _dateCtrl = TextEditingController(
    text: DateFormatUtils.todayDdMmYyyy(),
  );
  final TextEditingController _recipientCtrl = TextEditingController();
  final TextEditingController _subjectCtrl = TextEditingController();
  final TextEditingController _bodyCtrl = TextEditingController(
    text: 'Dear Sir / Madam,\n\n'
        'With reference to the above subject, we would like to inform you that '
        '...\n\n'
        'Thanking you for your continued support.',
  );
  final TextEditingController _enclosuresCtrl = TextEditingController();
  LetterTemplate _template = LetterTemplate.modern;
  bool _includeWatermark = true;
  bool _busy = false;

  @override
  void dispose() {
    _refNoCtrl.dispose();
    _dateCtrl.dispose();
    _recipientCtrl.dispose();
    _subjectCtrl.dispose();
    _bodyCtrl.dispose();
    _enclosuresCtrl.dispose();
    super.dispose();
  }

  void _wrapSelection(String prefix, String suffix, String placeholder) {
    final TextSelection sel = _bodyCtrl.selection;
    final String text = _bodyCtrl.text;
    if (!sel.isValid || sel.start < 0 || sel.end > text.length) {
      final String inserted = '$prefix$placeholder$suffix';
      _bodyCtrl.text = '$text$inserted';
      _bodyCtrl.selection = TextSelection.collapsed(
        offset: _bodyCtrl.text.length,
      );
      return;
    }
    final String selected = sel.textInside(text);
    final String inner = selected.isEmpty ? placeholder : selected;
    final String replacement = '$prefix$inner$suffix';
    _bodyCtrl.value = TextEditingValue(
      text: text.replaceRange(sel.start, sel.end, replacement),
      selection: TextSelection.collapsed(
        offset: sel.start + replacement.length,
      ),
    );
  }

  void _prefixCurrentLine(String prefix) {
    final String text = _bodyCtrl.text;
    final int offset = _bodyCtrl.selection.isValid
        ? _bodyCtrl.selection.start.clamp(0, text.length)
        : text.length;
    final int lineStart = offset == 0 ? 0 : text.lastIndexOf('\n', offset - 1) + 1;
    final String updated = text.replaceRange(lineStart, lineStart, prefix);
    _bodyCtrl.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: offset + prefix.length),
    );
  }

  Future<void> _pickRecipientFromParty() async {
    final List<PartyRecord> parties = await ref.read(
      activePartiesProvider.future,
    );
    if (!mounted) return;
    if (parties.isEmpty) {
      _snack('No parties found yet. Add a party first or type manually.');
      return;
    }
    final PartyRecord? chosen = await showDialog<PartyRecord>(
      context: context,
      builder: (BuildContext ctx) => SimpleDialog(
        title: const Text('Select Recipient Party'),
        children: parties
            .map(
              (PartyRecord p) => SimpleDialogOption(
                onPressed: () => Navigator.of(ctx).pop(p),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(p.name, style: Theme.of(ctx).textTheme.bodyMedium),
                    Text(
                      '${p.stateName} (${p.stateCode})'
                      '${p.railwayDivision.isNotEmpty ? ' • ${p.railwayDivision}' : ''}',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            )
            .toList(growable: false),
      ),
    );
    if (chosen == null) return;
    final String formatted = <String>[
      chosen.name,
      if (chosen.address.trim().isNotEmpty) chosen.address.trim(),
      '${chosen.stateName} (${chosen.stateCode})',
      if (chosen.railwayDivision.trim().isNotEmpty)
        'Railway Division: ${chosen.railwayDivision.trim()}',
    ].join('\n');
    setState(() => _recipientCtrl.text = formatted);
  }

  LetterDocumentInput _buildInput(CompanyRecord company) => LetterDocumentInput(
    company: company,
    refNo: _refNoCtrl.text.trim(),
    date: _dateCtrl.text.trim(),
    recipientBlock: _recipientCtrl.text,
    subject: _subjectCtrl.text,
    body: _bodyCtrl.text,
    enclosures: _enclosuresCtrl.text,
    includeWatermark: _includeWatermark,
    template: _template,
  );

  String _fileStem() {
    final String ref = _refNoCtrl.text.trim();
    if (ref.isNotEmpty) {
      return Validators.sanitizeInvoiceFilename('Letter_$ref');
    }
    return Validators.sanitizeInvoiceFilename(
      'Letter_${DateFormatUtils.todayDdMmYyyy().replaceAll('/', '-')}',
    );
  }

  Future<void> _preview(CompanyRecord company) async {
    setState(() => _busy = true);
    try {
      final BuiltLetterPdf built = await PdfLetterBuilder.build(
        _buildInput(company),
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => InvoicePreviewScreen(
            title: 'Letterhead Preview',
            pdfBytes: built.bytes,
            fileName: '${_fileStem()}.pdf',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _downloadUnsigned(CompanyRecord company) async {
    setState(() => _busy = true);
    try {
      final BuiltLetterPdf built = await PdfLetterBuilder.build(
        _buildInput(company),
      );
      final String fileName = '${_fileStem()}.pdf';
      final Uri? saved = await FilePicker.saveFile(
        fileName: fileName,
        bytes: built.bytes,
        mimeType: 'application/pdf',
        dialogTitle: 'Download Letter PDF (Print, Sign & Stamp)',
      );
      if (saved != null && mounted) {
        _snack('Letter saved: $fileName');
      }
    } catch (e) {
      if (mounted) _snack('PDF export failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signAndDownloadDsc(CompanyRecord company) async {
    final DscProvider dsc = ref.read(dscProviderProvider);
    if (!dsc.isSupported) {
      _snack(
        'Hardware eMudhra DSC signing is only available on Windows. '
        'Use Download PDF to print, sign & stamp manually.',
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final List<DscCertificate> certs = await dsc.listCertificates();
      if (!mounted) return;
      if (certs.isEmpty) {
        _snack('No valid signing certificate found. Insert eMudhra USB token.');
        return;
      }
      final DscCertificate? selected = await showDialog<DscCertificate>(
        context: context,
        builder: (BuildContext ctx) => SimpleDialog(
          title: const Text('Select eMudhra Certificate'),
          children: certs
              .map(
                (DscCertificate c) => SimpleDialogOption(
                  onPressed: () => Navigator.of(ctx).pop(c),
                  child: Text(c.subjectCommonName),
                ),
              )
              .toList(growable: false),
        ),
      );
      if (selected == null) return;

      final BuiltLetterPdf built = await PdfLetterBuilder.build(
        _buildInput(company),
      );
      final Uint8List signedBytes = await PdfLetterBuilder.signWithDsc(
        built: built,
        dscProvider: dsc,
        certificate: selected,
        subject: _subjectCtrl.text,
      );
      final String fileName = '${_fileStem()}_signed.pdf';
      final Uri? saved = await FilePicker.saveFile(
        fileName: fileName,
        bytes: signedBytes,
        mimeType: 'application/pdf',
        dialogTitle: 'Save Digitally Signed Letter PDF',
      );
      if (saved != null && mounted) {
        _snack('Signed letter saved: $fileName');
      }
    } catch (e) {
      if (mounted) _snack('DSC signing failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final CompanyRecord? company = ref.watch(activeCompanyProvider);
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    if (company == null) {
      return const Center(
        child: Text('Add a company first to draft official letterhead letters.'),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: <Widget>[
        Wrap(
          spacing: 12,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('Official Letters', style: theme.textTheme.headlineSmall),
                Text(
                  'Letterhead: ${company.name}  •  GSTIN: ${company.gstin}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _preview(company),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  label: const Text('Preview PDF'),
                ),
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : () => _downloadUnsigned(company),
                  icon: const Icon(Icons.download_outlined, size: 18),
                  label: const Text('Download PDF (Sign & Stamp)'),
                ),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _signAndDownloadDsc(company),
                  icon: const Icon(Icons.draw_outlined, size: 18),
                  label: const Text('Sign with eMudhra DSC'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: <Widget>[
                    SizedBox(
                      width: 240,
                      child: TextField(
                        controller: _refNoCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Ref. No. (optional)',
                          hintText: 'e.g., BPE/LTR/26-27/001',
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 180,
                      child: DatePickerField(
                        controller: _dateCtrl,
                        labelText: 'Date',
                      ),
                    ),
                    SizedBox(
                      width: 220,
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _includeWatermark,
                        onChanged: (bool v) =>
                            setState(() => _includeWatermark = v),
                        title: const Text('Company Watermark'),
                      ),
                    ),
                    SegmentedButton<LetterTemplate>(
                      key: const Key('letter_template_selector'),
                      segments: LetterTemplate.values
                          .map(
                            (LetterTemplate t) => ButtonSegment<LetterTemplate>(
                              value: t,
                              label: Text(t.label),
                            ),
                          )
                          .toList(growable: false),
                      selected: <LetterTemplate>{_template},
                      onSelectionChanged: (Set<LetterTemplate> selection) {
                        setState(() => _template = selection.first);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: _recipientCtrl,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'To (Recipient)',
                          hintText: 'Name, Designation, Address...',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: OutlinedButton.icon(
                        onPressed: _pickRecipientFromParty,
                        icon: const Icon(Icons.people_outline, size: 18),
                        label: const Text('Pick Party'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _subjectCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Subject',
                    hintText: 'Enter letter subject...',
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Body (Rich Formatting)',
                  style: theme.textTheme.labelLarge,
                ),
                const SizedBox(height: 6),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    border: Border.all(color: colors.outlineVariant),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Wrap(
                    spacing: 2,
                    runSpacing: 2,
                    children: <Widget>[
                      IconButton(
                        tooltip: 'Bold (**text**)',
                        icon: const Icon(Icons.format_bold, size: 19),
                        onPressed: () => _wrapSelection('**', '**', 'bold text'),
                      ),
                      IconButton(
                        tooltip: 'Italic (*text*)',
                        icon: const Icon(Icons.format_italic, size: 19),
                        onPressed: () => _wrapSelection('*', '*', 'italic text'),
                      ),
                      IconButton(
                        tooltip: 'Underline (__text__)',
                        icon: const Icon(Icons.format_underlined, size: 19),
                        onPressed: () =>
                            _wrapSelection('__', '__', 'underlined'),
                      ),
                      IconButton(
                        tooltip: 'Heading (## )',
                        icon: const Icon(Icons.title, size: 19),
                        onPressed: () => _prefixCurrentLine('## '),
                      ),
                      IconButton(
                        tooltip: 'Bullet List (- )',
                        icon: const Icon(Icons.format_list_bulleted, size: 19),
                        onPressed: () => _prefixCurrentLine('- '),
                      ),
                      IconButton(
                        tooltip: 'Numbered List (1. )',
                        icon: const Icon(Icons.format_list_numbered, size: 19),
                        onPressed: () => _prefixCurrentLine('1. '),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _bodyCtrl,
                  minLines: 10,
                  maxLines: 22,
                  decoration: const InputDecoration(
                    hintText:
                        'Write your letter... Use toolbar for Bold, Italic, Underline, Headings, and Lists.',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _enclosuresCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Enclosures (optional)',
                    hintText: 'e.g., Copy of PO, Inspection Certificate',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
