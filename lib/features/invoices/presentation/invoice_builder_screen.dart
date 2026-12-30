import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/indian_states.dart';
import '../../../core/utils/date_format_utils.dart';
import '../../../core/utils/gst_calculator.dart';
import '../../../core/utils/indian_currency.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/date_picker_field.dart';
import '../../../data/models/company_record.dart';
import '../../../data/models/invoice_record.dart';
import '../../../data/models/party_record.dart';
import '../../../data/models/product_record.dart';
import '../../../data/repositories/company_repo.dart';
import '../../../data/repositories/invoice_repo.dart';
import '../../../data/repositories/product_repo.dart';
import '../../../services/pdf/pdf_export_service.dart';
import '../../../services/pdf/pdf_invoice_builder.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/einvoice_mode_provider.dart';
import '../application/invoice_copies_provider.dart';
import '../application/invoice_round_off_provider.dart';
import '../application/invoice_watermark_provider.dart';
import 'invoice_preview_screen.dart';
import 'party_details_card.dart';

final class _EditableLine {
  _EditableLine({
    this.productId,
    this.isCustom = false,
    this.poNo = '',
    this.poDate = '',
    this.description = '',
    this.hsnCode = '',
    this.qtyText = '1',
    this.unit = 'NOS',
    this.rateText = '0.00',
    this.gstPctText = '',
  });

  String? productId;
  bool isCustom;
  bool saveToMaster = false;
  String shortName = '';
  String specs = '';
  String poNo;
  String poDate;
  String description;
  String hsnCode;

  /// Combined display description (`Product Name - (Specs)` for custom lines).
  String get effectiveDescription {
    if (isCustom) {
      final String n = shortName.trim();
      final String s = specs.trim();
      if (n.isNotEmpty) {
        return s.isEmpty ? n : '$n - ($s)';
      }
    }
    return description.trim();
  }
  String qtyText;
  String unit;
  String rateText;
  String gstPctText;

  int? get lineGstBps {
    final String trimmed = gstPctText.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    try {
      return IndianCurrency.parseRupeesToPaise(trimmed).clamp(0, 10000);
    } catch (_) {
      return null;
    }
  }

  /// Formats separate PO No. and Purchase Order Date into the DB column value.
  String get combinedOrderNoDate {
    final String no = poNo.trim();
    final String dt = poDate.trim();
    if (no.isNotEmpty && dt.isNotEmpty) {
      return '$no DT. $dt';
    }
    if (dt.isNotEmpty) {
      return 'DT. $dt';
    }
    return no;
  }

  static (String poNo, String poDate) splitOrderNoDate(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return ('', '');
    }
    final RegExpMatch? match = RegExp(
      r'^(.*?)\s*DT\.?\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (match != null) {
      return (match.group(1)!.trim(), match.group(2)!.trim());
    }
    return (trimmed, '');
  }

  Decimal get qtyDecimal => Decimal.tryParse(qtyText.trim()) ?? Decimal.zero;

  int get ratePaise {
    try {
      return IndianCurrency.parseRupeesToPaise(rateText);
    } catch (_) {
      return 0;
    }
  }
}

/// Invoice Builder screen supporting Draft creation/editing, live GST math,
/// Consignee default-receiver auto-fill, Custom items + Save to Master, and
/// strict read-only view for `SIGNED` invoices.
class InvoiceBuilderScreen extends ConsumerStatefulWidget {
  /// Creates an [InvoiceBuilderScreen]. Pass [duplicateFrom] to prefill a
  /// brand-new draft from an existing (draft or signed) invoice without
  /// modifying the source record.
  const InvoiceBuilderScreen({
    required this.company,
    required this.parties,
    required this.products,
    this.existing,
    this.existingItems = const <InvoiceItemRecord>[],
    this.duplicateFrom,
    this.duplicateFromItems = const <InvoiceItemRecord>[],
    super.key,
  });

  final CompanyRecord company;
  final List<PartyRecord> parties;
  final List<ProductRecord> products;
  final InvoiceRecord? existing;
  final List<InvoiceItemRecord> existingItems;
  final InvoiceRecord? duplicateFrom;
  final List<InvoiceItemRecord> duplicateFromItems;

  @override
  ConsumerState<InvoiceBuilderScreen> createState() =>
      _InvoiceBuilderScreenState();
}

class _InvoiceBuilderScreenState extends ConsumerState<InvoiceBuilderScreen> {
  late final TextEditingController _invDateCtrl;
  late final TextEditingController _challanNoCtrl;
  late final TextEditingController _challanDateCtrl;
  late final TextEditingController _vehicleNoCtrl;
  late final TextEditingController _supplyDtCtrl;
  late final TextEditingController _fwdRateCtrl;
  late final TextEditingController _frtCtrl;
  late final TextEditingController _gstPctCtrl;
  late final TextEditingController _packingCtrl;
  late final TextEditingController _enclosuresCtrl;
  late final TextEditingController _paymentTermsCtrl;
  late final TextEditingController _referenceCtrl;
  late final TextEditingController _dispatchedThroughCtrl;
  late final TextEditingController _destinationCtrl;
  late final TextEditingController _deliveryTermsCtrl;
  late final TextEditingController _irnCtrl;
  late final TextEditingController _ackNoCtrl;
  late final TextEditingController _ackDateCtrl;
  late final TextEditingController _signedQrCtrl;

  String? _receiverId;
  String? _consigneeId;
  late String _placeOfSupply;
  FwdMode _fwdMode = FwdMode.perUnit;
  TaxType? _taxTypeOverride;
  late List<_EditableLine> _lines;
  bool _saving = false;
  bool _challanManuallyEdited = false;
  String? _errorText;

  bool get _isReadOnly => widget.existing?.status == InvoiceStatus.signed;

  String _selectedRailwayDivision() {
    String divFor(String? id) {
      if (id == null) {
        return '';
      }
      for (final PartyRecord p in widget.parties) {
        if (p.id == id) {
          return p.railwayDivision.trim();
        }
      }
      return '';
    }

    final String consigneeDiv = divFor(_consigneeId);
    return consigneeDiv.isNotEmpty ? consigneeDiv : divFor(_receiverId);
  }

  String _previewInvoiceNo() => CompanyRepo.formatInvoiceNumber(
    prefix: widget.company.invPrefix,
    railwayDivision: _selectedRailwayDivision(),
    financialYear: widget.company.currentFy,
    deviceSeriesTag: widget.company.deviceSeriesTag,
    sequence: widget.company.nextSeq,
  );

  void _syncChallanNoWithInvoicePreview() {
    if (widget.existing == null && !_challanManuallyEdited) {
      _challanNoCtrl.text = _previewInvoiceNo();
    }
  }

  @override
  void initState() {
    super.initState();
    final InvoiceRecord? inv = widget.existing;
    final InvoiceRecord? seed = inv ?? widget.duplicateFrom;
    final List<InvoiceItemRecord> seedItems = inv != null
        ? widget.existingItems
        : widget.duplicateFromItems;
    final String today = DateFormatUtils.todayDdMmYyyy();

    _invDateCtrl = TextEditingController(
      text: inv == null ? today : DateFormatUtils.displayDdMmYyyy(inv.invDate),
    );
    _challanNoCtrl = TextEditingController(
      text: inv?.challanNo ?? _previewInvoiceNo(),
    );
    _challanManuallyEdited = inv != null;
    _challanDateCtrl = TextEditingController(
      text: inv == null
          ? today
          : DateFormatUtils.displayDdMmYyyy(inv.challanDate),
    );
    _vehicleNoCtrl = TextEditingController(text: inv?.vehicleNo ?? '');
    _supplyDtCtrl = TextEditingController(
      text: inv == null ? today : DateFormatUtils.displayDdMmYyyy(inv.supplyDt),
    );
    _fwdMode = seed?.fwdMode == 'FLAT' ? FwdMode.flat : FwdMode.perUnit;
    _fwdRateCtrl = TextEditingController(
      text: seed == null
          ? '0.00'
          : IndianCurrency.paiseToDecimal(seed.fwdRatePaise).toString(),
    );
    _frtCtrl = TextEditingController(
      text: seed == null
          ? '0.00'
          : IndianCurrency.paiseToDecimal(seed.frtPaise).toString(),
    );
    _gstPctCtrl = TextEditingController(
      text: seed == null ? '18' : IndianCurrency.formatGstBps(seed.gstBps),
    );
    _packingCtrl = TextEditingController(text: seed?.packingNote ?? '');
    _enclosuresCtrl = TextEditingController(
      text: seed?.enclosures ?? widget.company.defaultEnclosures,
    );
    _paymentTermsCtrl = TextEditingController(text: seed?.paymentTerms ?? '');
    _referenceCtrl = TextEditingController(text: seed?.referenceNoDate ?? '');
    _dispatchedThroughCtrl = TextEditingController(
      text: seed?.dispatchedThrough ?? '',
    );
    _destinationCtrl = TextEditingController(text: seed?.destination ?? '');
    _deliveryTermsCtrl = TextEditingController(text: seed?.deliveryTerms ?? '');
    _irnCtrl = TextEditingController(text: seed?.irn ?? '');
    _ackNoCtrl = TextEditingController(text: seed?.ackNo ?? '');
    _ackDateCtrl = TextEditingController(
      text: seed == null || seed.ackDate.isEmpty
          ? ''
          : DateFormatUtils.displayDdMmYyyy(seed.ackDate),
    );
    _signedQrCtrl = TextEditingController(text: seed?.signedQrCode ?? '');
    _receiverId = seed?.receiverId;
    _consigneeId = seed?.consigneeId;
    _placeOfSupply = seed?.placeOfSupply ?? widget.company.stateCode;

    if (seedItems.isNotEmpty) {
      _lines = seedItems
          .map((InvoiceItemRecord item) {
            final (String poNo, String poDate) =
                _EditableLine.splitOrderNoDate(item.orderNoDate);
            return _EditableLine(
              productId: item.productId,
              isCustom: item.productId == null,
              poNo: poNo,
              poDate: poDate.isEmpty
                  ? ''
                  : DateFormatUtils.displayDdMmYyyy(poDate),
              description: item.description,
              hsnCode: item.hsnCode,
              qtyText: item.qtyDecimal,
              unit: item.unit,
              rateText: IndianCurrency.paiseToDecimal(item.ratePaise).toString(),
              gstPctText: item.gstBps == null
                  ? ''
                  : IndianCurrency.formatGstBps(item.gstBps!),
            );
          })
          .toList();
    } else {
      _lines = <_EditableLine>[_EditableLine(isCustom: widget.products.isEmpty)];
    }
  }

  @override
  void dispose() {
    _invDateCtrl.dispose();
    _challanNoCtrl.dispose();
    _challanDateCtrl.dispose();
    _vehicleNoCtrl.dispose();
    _supplyDtCtrl.dispose();
    _fwdRateCtrl.dispose();
    _frtCtrl.dispose();
    _gstPctCtrl.dispose();
    _packingCtrl.dispose();
    _enclosuresCtrl.dispose();
    _paymentTermsCtrl.dispose();
    _referenceCtrl.dispose();
    _dispatchedThroughCtrl.dispose();
    _destinationCtrl.dispose();
    _deliveryTermsCtrl.dispose();
    _irnCtrl.dispose();
    _ackNoCtrl.dispose();
    _ackDateCtrl.dispose();
    _signedQrCtrl.dispose();
    super.dispose();
  }

  int _safePaise(String text) {
    try {
      return text.trim().isEmpty ? 0 : IndianCurrency.parseRupeesToPaise(text);
    } catch (_) {
      return 0;
    }
  }

  GstCalculationResult _calculateLive() {
    final int gstBps = _safePaise(_gstPctCtrl.text).clamp(0, 10000);
    return GstCalculator.calculate(
      GstCalculationInput(
        lines: _lines
            .map(
              (_EditableLine l) => GstLineInput(
                quantity: l.qtyDecimal < Decimal.zero
                    ? Decimal.zero
                    : l.qtyDecimal,
                ratePaise: l.ratePaise < 0 ? 0 : l.ratePaise,
                gstBps: l.lineGstBps,
              ),
            )
            .toList(growable: false),
        sellerStateCode: widget.company.stateCode,
        placeOfSupplyStateCode: _placeOfSupply,
        gstBps: gstBps,
        fwdMode: _fwdMode,
        fwdRatePaise: _safePaise(_fwdRateCtrl.text),
        frtPaise: _safePaise(_frtCtrl.text),
        taxTypeOverride: _taxTypeOverride,
      ),
    );
  }

  void _onConsigneeSelected(String? id) {
    setState(() {
      _consigneeId = id;
      if (id == null) {
        return;
      }
      for (final PartyRecord p in widget.parties) {
        if (p.id == id) {
          _placeOfSupply = p.defaultPos;
          if (p.defaultReceiverId != null) {
            _receiverId = p.defaultReceiverId;
          }
          break;
        }
      }
      _syncChallanNoWithInvoicePreview();
    });
  }

  Future<InvoiceRecord?> _saveDraft() async {
    if (_isReadOnly) {
      return widget.existing;
    }
    if (_receiverId == null || _consigneeId == null) {
      setState(() => _errorText = 'Select both Receiver and Consignee.');
      return null;
    }
    if (_lines.isEmpty ||
        _lines.any((_EditableLine l) => l.effectiveDescription.isEmpty)) {
      setState(() => _errorText = 'Add at least one item with product name.');
      return null;
    }

    await ref.read(appDatabaseProvider.future);
    final InvoiceRepo? invoiceRepo = ref.read(invoiceRepoProvider);
    final ProductRepo? productRepo = ref.read(productRepoProvider);
    if (invoiceRepo == null) {
      return null;
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });

    try {
      final GstCalculationResult calc = _calculateLive();
      final List<InvoiceItemDraftInput> itemInputs = <InvoiceItemDraftInput>[];

      for (int i = 0; i < _lines.length; i++) {
        final _EditableLine line = _lines[i];
        String? prodId = line.isCustom ? null : line.productId;
        final String combinedDesc = line.effectiveDescription;
        if (line.isCustom && line.saveToMaster && productRepo != null) {
          final String shortName = line.shortName.trim().isNotEmpty
              ? line.shortName.trim()
              : combinedDesc.split('\n').first;
          final ProductRecord created = await productRepo.create(
            companyId: widget.company.id,
            shortName: shortName,
            specs: line.specs.trim(),
            fullDescription: combinedDesc,
            hsnCode: line.hsnCode.trim(),
            defaultUnit: line.unit.trim().toUpperCase(),
            defaultRatePaise: line.ratePaise,
            defaultGstBps: calc.gstBps,
            defaultFwdPaise: _fwdMode == FwdMode.perUnit
                ? _safePaise(_fwdRateCtrl.text)
                : 0,
          );
          prodId = created.id;
          line.productId = prodId;
          line.saveToMaster = false;
        }
        itemInputs.add(
          InvoiceItemDraftInput(
            productId: prodId,
            orderNoDate: line.combinedOrderNoDate,
            description: combinedDesc,
            hsnCode: line.hsnCode.trim(),
            qtyDecimal: line.qtyDecimal.toString(),
            unit: line.unit.trim().toUpperCase(),
            ratePaise: line.ratePaise,
            amountPaise: calc.lineAmountsPaise[i],
            gstBps: line.lineGstBps,
          ),
        );
      }

      final InvoiceRecord saved;
      final InvoiceRecord? existing = widget.existing;
      final String fwdModeDb = _fwdMode == FwdMode.perUnit
          ? 'PER_UNIT'
          : 'FLAT';
      final String taxTypeDb = calc.effectiveTaxType == TaxType.igst
          ? 'IGST'
          : 'CGST_SGST';

      if (existing == null) {
        saved = await invoiceRepo.createDraft(
          companyId: widget.company.id,
          invDate: _invDateCtrl.text.trim(),
          challanNo: _challanNoCtrl.text.trim(),
          challanDate: _challanDateCtrl.text.trim(),
          vehicleNo: _vehicleNoCtrl.text.trim(),
          supplyDt: _supplyDtCtrl.text.trim(),
          placeOfSupply: _placeOfSupply,
          receiverId: _receiverId!,
          consigneeId: _consigneeId!,
          grossPaise: calc.grossPaise,
          fwdMode: fwdModeDb,
          fwdRatePaise: _safePaise(_fwdRateCtrl.text),
          fwdTotalPaise: calc.fwdTotalPaise,
          frtPaise: calc.frtPaise,
          taxablePaise: calc.taxablePaise,
          taxType: taxTypeDb,
          gstBps: calc.gstBps,
          cgstPaise: calc.cgstPaise,
          sgstPaise: calc.sgstPaise,
          igstPaise: calc.igstPaise,
          netPaise: calc.netPaise,
          packingNote: _packingCtrl.text.trim(),
          enclosures: _enclosuresCtrl.text.trim(),
          paymentTerms: _paymentTermsCtrl.text.trim(),
          referenceNoDate: _referenceCtrl.text.trim(),
          dispatchedThrough: _dispatchedThroughCtrl.text.trim(),
          destination: _destinationCtrl.text.trim(),
          deliveryTerms: _deliveryTermsCtrl.text.trim(),
          irn: _irnCtrl.text.trim(),
          ackNo: _ackNoCtrl.text.trim(),
          ackDate: _ackDateCtrl.text.trim(),
          signedQrCode: _signedQrCtrl.text.trim(),
          items: itemInputs,
        );
      } else {
        saved = await invoiceRepo.updateDraft(
          draft: InvoiceRecord(
            id: existing.id,
            updatedAtUtc: existing.updatedAtUtc,
            syncVersion: existing.syncVersion,
            originDeviceId: existing.originDeviceId,
            companyId: existing.companyId,
            invNo: existing.invNo,
            invDate: _invDateCtrl.text.trim(),
            challanNo: _challanNoCtrl.text.trim(),
            challanDate: _challanDateCtrl.text.trim(),
            vehicleNo: _vehicleNoCtrl.text.trim(),
            supplyDt: _supplyDtCtrl.text.trim(),
            placeOfSupply: _placeOfSupply,
            receiverId: existing.receiverId,
            receiverSnapshotJson: existing.receiverSnapshotJson,
            consigneeId: existing.consigneeId,
            consigneeSnapshotJson: existing.consigneeSnapshotJson,
            sellerSnapshotJson: existing.sellerSnapshotJson,
            grossPaise: calc.grossPaise,
            fwdMode: fwdModeDb,
            fwdRatePaise: _safePaise(_fwdRateCtrl.text),
            fwdTotalPaise: calc.fwdTotalPaise,
            frtPaise: calc.frtPaise,
            taxablePaise: calc.taxablePaise,
            taxType: taxTypeDb,
            gstBps: calc.gstBps,
            cgstPaise: calc.cgstPaise,
            sgstPaise: calc.sgstPaise,
            igstPaise: calc.igstPaise,
            netPaise: calc.netPaise,
            packingNote: _packingCtrl.text.trim(),
            enclosures: _enclosuresCtrl.text.trim(),
            paymentTerms: _paymentTermsCtrl.text.trim(),
            referenceNoDate: _referenceCtrl.text.trim(),
            dispatchedThrough: _dispatchedThroughCtrl.text.trim(),
            destination: _destinationCtrl.text.trim(),
            deliveryTerms: _deliveryTermsCtrl.text.trim(),
            irn: _irnCtrl.text.trim(),
            ackNo: _ackNoCtrl.text.trim(),
            ackDate: _ackDateCtrl.text.trim(),
            signedQrCode: _signedQrCtrl.text.trim(),
            status: existing.status,
          ),
          items: itemInputs,
        );
      }

      ref.read(dataRevisionProvider.notifier).bump();
      if (mounted) {
        Navigator.of(context).pop(saved);
      }
      return saved;
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _previewExisting() async {
    final InvoiceRecord? existing = widget.existing;
    if (existing == null) {
      return;
    }
    final BuiltInvoicePdf built = await PdfInvoiceBuilder.build(
      invoice: existing,
      items: widget.existingItems,
      includeWatermark: ref.read(invoiceWatermarkProvider),
      copyLabels: ref.read(invoiceCopyModeProvider).labels,
      roundOffToRupee: ref.read(invoiceRoundOffProvider),
    );
    if (!mounted) {
      return;
    }
    final String safeName = Validators.sanitizeInvoiceFilename(existing.invNo);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InvoicePreviewScreen(
          title: 'Preview ${existing.invNo}',
          pdfBytes: built.bytes,
          fileName: '$safeName.pdf',
        ),
      ),
    );
  }

  Future<void> _downloadExisting() async {
    final InvoiceRecord? existing = widget.existing;
    if (existing == null) {
      return;
    }
    final PdfExportResult? exported = await PdfExportService()
        .downloadInvoicePdf(
          invoice: existing,
          items: widget.existingItems,
          includeWatermark: ref.read(invoiceWatermarkProvider),
          copyLabels: ref.read(invoiceCopyModeProvider).labels,
          roundOffToRupee: ref.read(invoiceRoundOffProvider),
        );
    if (exported != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            exported.isDigitallySigned
                ? 'Signed PDF saved: ${exported.fileName}'
                : 'Unsigned PDF saved: ${exported.fileName}',
          ),
        ),
      );
    }
  }

  Map<String, Object?>? _resolvePartySnapshot({
    required String? partyId,
    required String? frozenJson,
  }) {
    if (_isReadOnly && frozenJson != null && frozenJson.trim().isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(frozenJson);
        if (decoded is Map<String, Object?>) {
          return decoded;
        }
      } catch (_) {
        // Fall through to master lookup if snapshot JSON is malformed.
      }
    }
    if (partyId == null) {
      return null;
    }
    for (final PartyRecord p in widget.parties) {
      if (p.id == partyId) {
        return p.toInvoiceSnapshot();
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final GstCalculationResult calc = _calculateLive();

    final List<PartyRecord> receivers = widget.parties
        .where((PartyRecord p) => p.role != PartyRole.consignee)
        .toList(growable: false);
    final List<PartyRecord> consignees = widget.parties
        .where((PartyRecord p) => p.role != PartyRole.receiver)
        .toList(growable: false);
    final Map<String, Object?>? consigneeSnapshot = _resolvePartySnapshot(
      partyId: _consigneeId,
      frozenJson: widget.existing?.consigneeSnapshotJson,
    );
    final Map<String, Object?>? receiverSnapshot = _resolvePartySnapshot(
      partyId: _receiverId,
      frozenJson: widget.existing?.receiverSnapshotJson,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isReadOnly
              ? 'Invoice ${widget.existing!.invNo} (SIGNED - Read Only)'
              : widget.existing == null
              ? (widget.duplicateFrom != null
                    ? 'New Invoice Draft (Copy)'
                    : 'New Invoice Draft')
              : 'Edit Draft ${widget.existing!.invNo}',
        ),
        actions: <Widget>[
          if (widget.existing != null) ...<Widget>[
            IconButton(
              tooltip: 'Download PDF',
              icon: const Icon(Icons.download_outlined),
              onPressed: _downloadExisting,
            ),
            IconButton(
              tooltip: 'Preview PDF',
              icon: const Icon(Icons.picture_as_pdf_outlined),
              onPressed: _previewExisting,
            ),
          ],
          if (!_isReadOnly)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.icon(
                onPressed: _saving ? null : _saveDraft,
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save Draft'),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: <Widget>[
          if (_errorText != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _errorText!,
                style: theme.textTheme.bodyMedium?.copyWith(color: colors.error),
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text('Parties & Dispatch', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: const Key('consignee_picker'),
                          isExpanded: true,
                          initialValue: consignees.any((p) => p.id == _consigneeId)
                              ? _consigneeId
                              : null,
                          decoration: const InputDecoration(
                            labelText: 'Consignee (Shipped To) *',
                          ),
                          items: consignees
                              .map(
                                (PartyRecord p) => DropdownMenuItem<String>(
                                  value: p.id,
                                  child: Text(
                                    '${p.name} (${p.stateCode})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(growable: false),
                          onChanged: _isReadOnly ? null : _onConsigneeSelected,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: const Key('receiver_picker'),
                          isExpanded: true,
                          initialValue: receivers.any((p) => p.id == _receiverId)
                              ? _receiverId
                              : null,
                          decoration: const InputDecoration(
                            labelText: 'Receiver (Billed To) *',
                          ),
                          items: receivers
                              .map(
                                (PartyRecord p) => DropdownMenuItem<String>(
                                  value: p.id,
                                  child: Text(
                                    '${p.name} (${p.stateCode})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(growable: false),
                          onChanged: _isReadOnly
                              ? null
                              : (String? id) => setState(() {
                                  _receiverId = id;
                                  _syncChallanNoWithInvoicePreview();
                                }),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints constraints) {
                      final Widget consigneeCard = PartyDetailsCard(
                        key: const Key('consignee_details_card'),
                        title: 'Consignee Details (Shipped To)',
                        snapshot: consigneeSnapshot,
                        isFrozenSnapshot: _isReadOnly,
                      );
                      final Widget receiverCard = PartyDetailsCard(
                        key: const Key('receiver_details_card'),
                        title: 'Receiver Details (Billed To)',
                        snapshot: receiverSnapshot,
                        isFrozenSnapshot: _isReadOnly,
                      );
                      if (constraints.maxWidth >= 680) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Expanded(child: consigneeCard),
                            const SizedBox(width: 12),
                            Expanded(child: receiverCard),
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          consigneeCard,
                          const SizedBox(height: 10),
                          receiverCard,
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: <Widget>[
                      SizedBox(
                        width: 170,
                        child: DatePickerField(
                          key: const Key('invoice_date_field'),
                          controller: _invDateCtrl,
                          enabled: !_isReadOnly,
                          labelText: 'Invoice Date',
                        ),
                      ),
                      SizedBox(
                        width: 190,
                        child: TextField(
                          key: const Key('challan_no_field'),
                          controller: _challanNoCtrl,
                          enabled: !_isReadOnly,
                          onChanged: (_) => _challanManuallyEdited = true,
                          decoration: const InputDecoration(
                            labelText: 'Challan No.',
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 170,
                        child: DatePickerField(
                          key: const Key('challan_date_field'),
                          controller: _challanDateCtrl,
                          enabled: !_isReadOnly,
                          labelText: 'Challan Date',
                        ),
                      ),
                      SizedBox(
                        width: 160,
                        child: TextField(
                          controller: _vehicleNoCtrl,
                          enabled: !_isReadOnly,
                          decoration: const InputDecoration(
                            labelText: 'Vehicle No.',
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 210,
                        child: DatePickerField(
                          key: const Key('supply_date_field'),
                          controller: _supplyDtCtrl,
                          enabled: !_isReadOnly,
                          includeTime: true,
                          labelText: 'Supply Date & Time',
                        ),
                      ),
                      SizedBox(
                        width: 240,
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: _placeOfSupply,
                          decoration: const InputDecoration(
                            labelText: 'Place of Supply',
                          ),
                          items: IndianStates.active
                              .map(
                                (IndianState s) => DropdownMenuItem<String>(
                                  value: s.code,
                                  child: Text(
                                    '${s.code} - ${s.name}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(growable: false),
                          onChanged: _isReadOnly
                              ? null
                              : (String? v) {
                                  if (v != null) {
                                    setState(() => _placeOfSupply = v);
                                  }
                                },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text('Line Items', style: theme.textTheme.titleMedium),
                      const Spacer(),
                      if (!_isReadOnly)
                        TextButton.icon(
                          onPressed: () =>
                              setState(() => _lines.add(_EditableLine())),
                          icon: const Icon(Icons.add),
                          label: const Text('Add Line'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (int i = 0; i < _lines.length; i++)
                    _buildLineCard(i, calc.lineAmountsPaise[i], colors),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text('Charges, Tax & Footer', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      SegmentedButton<FwdMode>(
                        segments: const <ButtonSegment<FwdMode>>[
                          ButtonSegment<FwdMode>(
                            value: FwdMode.perUnit,
                            label: Text('FWD / Unit'),
                          ),
                          ButtonSegment<FwdMode>(
                            value: FwdMode.flat,
                            label: Text('FWD Flat'),
                          ),
                        ],
                        selected: <FwdMode>{_fwdMode},
                        onSelectionChanged: _isReadOnly
                            ? null
                            : (Set<FwdMode> s) =>
                                  setState(() => _fwdMode = s.first),
                      ),
                      SizedBox(
                        width: 140,
                        child: TextField(
                          controller: _fwdRateCtrl,
                          enabled: !_isReadOnly,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(labelText: 'FWD (Rs.)'),
                        ),
                      ),
                      SizedBox(
                        width: 140,
                        child: TextField(
                          controller: _frtCtrl,
                          enabled: !_isReadOnly,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(labelText: 'FRT (Rs.)'),
                        ),
                      ),
                      SizedBox(
                        width: 110,
                        child: TextField(
                          controller: _gstPctCtrl,
                          enabled: !_isReadOnly,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(labelText: 'GST %'),
                        ),
                      ),
                      SegmentedButton<TaxType?>(
                        segments: const <ButtonSegment<TaxType?>>[
                          ButtonSegment<TaxType?>(
                            value: null,
                            label: Text('Auto'),
                          ),
                          ButtonSegment<TaxType?>(
                            value: TaxType.igst,
                            label: Text('IGST'),
                          ),
                          ButtonSegment<TaxType?>(
                            value: TaxType.cgstSgst,
                            label: Text('CGST+SGST'),
                          ),
                        ],
                        selected: <TaxType?>{_taxTypeOverride},
                        onSelectionChanged: _isReadOnly
                            ? null
                            : (Set<TaxType?> s) =>
                                  setState(() => _taxTypeOverride = s.first),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: _packingCtrl,
                          enabled: !_isReadOnly,
                          decoration: const InputDecoration(
                            labelText: 'Packing Note',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _enclosuresCtrl,
                          enabled: !_isReadOnly,
                          decoration: const InputDecoration(
                            labelText: 'Enclosures',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 8),
                    title: Text(
                      'Trade & Dispatch Details (optional)',
                      style: theme.textTheme.labelLarge,
                    ),
                    subtitle: Text(
                      'Payment terms, reference no., transporter, destination, delivery terms (hidden on PDF when blank).',
                      style: theme.textTheme.bodySmall,
                    ),
                    children: <Widget>[
                      const SizedBox(height: 6),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: TextField(
                              controller: _paymentTermsCtrl,
                              enabled: !_isReadOnly,
                              decoration: const InputDecoration(
                                labelText: 'Mode / Terms of Payment',
                                hintText: 'e.g., 30 Days Credit / NEFT',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _referenceCtrl,
                              enabled: !_isReadOnly,
                              decoration: const InputDecoration(
                                labelText: 'Reference No. & Date',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: TextField(
                              controller: _dispatchedThroughCtrl,
                              enabled: !_isReadOnly,
                              decoration: const InputDecoration(
                                labelText: 'Dispatched Through',
                                hintText: 'e.g., VRL Logistics / Rail',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _destinationCtrl,
                              enabled: !_isReadOnly,
                              decoration: const InputDecoration(
                                labelText: 'Destination',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _deliveryTermsCtrl,
                        enabled: !_isReadOnly,
                        decoration: const InputDecoration(
                          labelText: 'Terms of Delivery',
                          hintText: 'e.g., F.O.R. Destination / Ex-Works',
                        ),
                      ),
                    ],
                  ),
                  if (ref.watch(einvoiceModeProvider) ||
                      _irnCtrl.text.trim().isNotEmpty)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: const EdgeInsets.only(bottom: 8),
                      title: Text(
                        'e-Invoice Details (Optional — >₹5 Cr Turnover)',
                        style: theme.textTheme.labelLarge,
                      ),
                      subtitle: Text(
                        'Skip for <₹5 Cr turnover (hidden on PDF when blank). Paste free NIC portal IRN, Ack No., and Signed QR string.',
                        style: theme.textTheme.bodySmall,
                      ),
                      children: <Widget>[
                        const SizedBox(height: 6),
                        TextField(
                          controller: _irnCtrl,
                          enabled: !_isReadOnly,
                          decoration: const InputDecoration(
                            labelText: 'IRN (Invoice Reference Number)',
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: TextField(
                                controller: _ackNoCtrl,
                                enabled: !_isReadOnly,
                                decoration: const InputDecoration(
                                  labelText: 'Ack No.',
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DatePickerField(
                                controller: _ackDateCtrl,
                                enabled: !_isReadOnly,
                                labelText: 'Ack Date',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _signedQrCtrl,
                          enabled: !_isReadOnly,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'Signed QR Code String (from NIC Portal)',
                            hintText:
                                'Paste SignedQRCode payload to render offline vector QR on invoice...',
                          ),
                        ),
                      ],
                    ),
                  if (!_isReadOnly) ...<Widget>[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 24,
                      runSpacing: 4,
                      children: <Widget>[
                        SizedBox(
                          width: 220,
                          child: SwitchListTile(
                            key: const Key('builder_watermark_toggle'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: ref.watch(invoiceWatermarkProvider),
                            onChanged: (bool v) => ref
                                .read(invoiceWatermarkProvider.notifier)
                                .setEnabled(v),
                            title: const Text('Company Watermark'),
                          ),
                        ),
                        SizedBox(
                          width: 220,
                          child: SwitchListTile(
                            key: const Key('builder_copies_toggle'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value:
                                ref.watch(invoiceCopyModeProvider) ==
                                InvoiceCopyMode.triplicate,
                            onChanged: (bool v) => ref
                                .read(invoiceCopyModeProvider.notifier)
                                .setTriplicate(v),
                            title: const Text('All 3 Copies'),
                          ),
                        ),
                        SizedBox(
                          width: 220,
                          child: SwitchListTile(
                            key: const Key('builder_round_off_toggle'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: ref.watch(invoiceRoundOffProvider),
                            onChanged: (bool v) => ref
                                .read(invoiceRoundOffProvider.notifier)
                                .setEnabled(v),
                            title: const Text('Round-Off to ₹1'),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const Divider(height: 28),
                  _summaryRow('Gross Amount', calc.grossPaise, theme),
                  _summaryRow('FWD Total', calc.fwdTotalPaise, theme),
                  _summaryRow('FRT Charges', calc.frtPaise, theme),
                  _summaryRow('Taxable Value', calc.taxablePaise, theme, bold: true),
                  _summaryRow('CGST', calc.cgstPaise, theme),
                  _summaryRow('SGST', calc.sgstPaise, theme),
                  _summaryRow('IGST', calc.igstPaise, theme),
                  _summaryRow('Net Amount', calc.netPaise, theme, bold: true),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLineCard(int index, int amountPaise, ColorScheme colors) {
    final _EditableLine line = _lines[index];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text('Item ${index + 1}'),
                  FilterChip(
                    label: const Text('Custom Item'),
                    selected: line.isCustom,
                    onSelected: _isReadOnly
                        ? null
                        : (bool v) => setState(() {
                            line.isCustom = v;
                            if (v) {
                              line.productId = null;
                            } else {
                              line.saveToMaster = false;
                            }
                          }),
                  ),
                  if (line.isCustom && !_isReadOnly)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Checkbox(
                          value: line.saveToMaster,
                          onChanged: (bool? v) =>
                              setState(() => line.saveToMaster = v ?? false),
                        ),
                        const Text('Save to Product Master'),
                      ],
                    ),
                  Text(
                    'Amount: Rs. ${IndianCurrency.formatPaise(amountPaise)}',
                  ),
                  if (!_isReadOnly && _lines.length > 1)
                    IconButton(
                      tooltip: 'Remove line',
                      icon: Icon(Icons.close, color: colors.error),
                      onPressed: () => setState(() => _lines.removeAt(index)),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (!line.isCustom)
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue:
                      widget.products.any((p) => p.id == line.productId)
                      ? line.productId
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Select Product from Master',
                  ),
                  items: widget.products
                      .map(
                        (ProductRecord p) => DropdownMenuItem<String>(
                          value: p.id,
                          child: Text(
                            '${p.displayName} (HSN ${p.hsnCode})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: _isReadOnly
                      ? null
                      : (String? id) {
                          if (id == null) {
                            return;
                          }
                          final ProductRecord prod = widget.products.firstWhere(
                            (ProductRecord p) => p.id == id,
                          );
                          setState(() {
                            line
                              ..productId = prod.id
                              ..shortName = prod.displayName
                              ..description = prod.fullDescription
                              ..hsnCode = prod.hsnCode
                              ..unit = prod.defaultUnit
                              ..rateText = IndianCurrency.paiseToDecimal(
                                prod.defaultRatePaise,
                              ).toString()
                              ..gstPctText = IndianCurrency.formatGstBps(
                                prod.defaultGstBps,
                              );
                            if (index == 0 || _gstPctCtrl.text.trim().isEmpty) {
                              _gstPctCtrl.text = IndianCurrency.formatGstBps(
                                prod.defaultGstBps,
                              );
                            }
                            if (prod.defaultFwdPaise > 0) {
                              _fwdRateCtrl.text = IndianCurrency.paiseToDecimal(
                                prod.defaultFwdPaise,
                              ).toString();
                            }
                          });
                        },
                ),
              const SizedBox(height: 8),
              if (line.isCustom) ...<Widget>[
                TextFormField(
                  key: ValueKey<String>('cname_${index}_${line.isCustom}'),
                  initialValue: line.shortName.isNotEmpty
                      ? line.shortName
                      : line.description,
                  enabled: !_isReadOnly,
                  decoration: const InputDecoration(
                    labelText: 'Product Name *',
                  ),
                  onChanged: (String v) {
                    line.shortName = v;
                    line.description = line.effectiveDescription;
                  },
                ),
                const SizedBox(height: 8),
                TextFormField(
                  key: ValueKey<String>('cspecs_${index}_${line.isCustom}'),
                  initialValue: line.specs,
                  enabled: !_isReadOnly,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Specs / Drawing Alteration (optional)',
                    helperText: 'Shown on invoices as: Product Name - (Specs)',
                  ),
                  onChanged: (String v) {
                    line.specs = v;
                    line.description = line.effectiveDescription;
                  },
                ),
              ] else
                TextFormField(
                  key: ValueKey<String>('desc_${index}_${line.productId}'),
                  initialValue: line.description,
                  enabled: !_isReadOnly,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Description'),
                  onChanged: (String v) => line.description = v,
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: <Widget>[
                  SizedBox(
                    width: 170,
                    child: TextFormField(
                      initialValue: line.poNo,
                      enabled: !_isReadOnly,
                      decoration: const InputDecoration(
                        labelText: 'PO / Order No.',
                      ),
                      onChanged: (String v) => line.poNo = v,
                    ),
                  ),
                  SizedBox(
                    width: 175,
                    child: TextFormField(
                      key: ValueKey<String>('podate_${index}_${line.poDate}'),
                      initialValue: line.poDate,
                      enabled: !_isReadOnly,
                      readOnly: true,
                      onTap: _isReadOnly
                          ? null
                          : () => _pickPoDate(line),
                      decoration: InputDecoration(
                        labelText: 'PO Date',
                        hintText: 'DD/MM/YYYY',
                        suffixIcon: _isReadOnly
                            ? null
                            : IconButton(
                                tooltip: 'Pick PO Date',
                                icon: const Icon(
                                  Icons.calendar_today_outlined,
                                  size: 16,
                                ),
                                onPressed: () => _pickPoDate(line),
                              ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 100,
                    child: TextFormField(
                      key: ValueKey<String>('hsn_${index}_${line.productId}'),
                      initialValue: line.hsnCode,
                      enabled: !_isReadOnly,
                      decoration: const InputDecoration(labelText: 'HSN'),
                      onChanged: (String v) => line.hsnCode = v,
                    ),
                  ),
                  SizedBox(
                    width: 100,
                    child: TextFormField(
                      initialValue: line.qtyText,
                      enabled: !_isReadOnly,
                      decoration: const InputDecoration(labelText: 'Qty'),
                      onChanged: (String v) => setState(() => line.qtyText = v),
                    ),
                  ),
                  SizedBox(
                    width: 90,
                    child: TextFormField(
                      key: ValueKey<String>('unit_${index}_${line.productId}'),
                      initialValue: line.unit,
                      enabled: !_isReadOnly,
                      decoration: const InputDecoration(labelText: 'Unit'),
                      onChanged: (String v) => line.unit = v,
                    ),
                  ),
                  SizedBox(
                    width: 120,
                    child: TextFormField(
                      key: ValueKey<String>('rate_${index}_${line.productId}'),
                      initialValue: line.rateText,
                      enabled: !_isReadOnly,
                      decoration: const InputDecoration(
                        labelText: 'Rate (Rs.)',
                      ),
                      onChanged: (String v) => setState(() => line.rateText = v),
                    ),
                  ),
                  SizedBox(
                    width: 90,
                    child: TextFormField(
                      key: ValueKey<String>('gst_${index}_${line.productId}'),
                      initialValue: line.gstPctText,
                      enabled: !_isReadOnly,
                      decoration: InputDecoration(
                        labelText: 'GST %',
                        hintText: _gstPctCtrl.text.trim().isEmpty
                            ? '18'
                            : _gstPctCtrl.text.trim(),
                      ),
                      onChanged: (String v) =>
                          setState(() => line.gstPctText = v),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickPoDate(_EditableLine line) async {
    final DateTime initial =
        DateFormatUtils.tryParseDate(line.poDate) ?? DateTime.now();
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => line.poDate = DateFormatUtils.formatDdMmYyyy(picked));
    }
  }

  Widget _summaryRow(
    String label,
    int paise,
    ThemeData theme, {
    bool bold = false,
  }) {
    final TextStyle? style = bold
        ? theme.textTheme.titleSmall
        : theme.textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(label, style: style),
          Text('Rs. ${IndianCurrency.formatPaise(paise)}', style: style),
        ],
      ),
    );
  }
}
