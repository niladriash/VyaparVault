import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/date_format_utils.dart';
import '../../../core/utils/gst_calculator.dart';
import '../../../core/utils/indian_currency.dart';
import '../../../core/utils/validators.dart';
import '../../../data/models/company_record.dart';
import '../../../data/models/invoice_record.dart';
import '../../../data/models/party_record.dart';
import '../../../data/models/product_record.dart';
import '../../../data/repositories/company_repo.dart';
import '../../../data/repositories/invoice_repo.dart';
import '../../../services/pdf/pdf_export_service.dart';
import '../../../services/pdf/pdf_invoice_builder.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/invoice_builder_save_helper.dart';
import '../application/invoice_copies_provider.dart';
import '../application/invoice_round_off_provider.dart';
import '../application/invoice_watermark_provider.dart';
import 'invoice_preview_screen.dart';
import 'widgets/editable_invoice_line.dart';
import 'widgets/invoice_builder_charges_card.dart';
import 'widgets/invoice_builder_parties_card.dart';
import 'widgets/invoice_line_item_card.dart';

/// Invoice Builder screen supporting Draft creation/editing, live GST math,
/// Consignee default-receiver auto-fill, Custom items + Save to Master, and
/// strict read-only view for `SIGNED` invoices.
class InvoiceBuilderScreen extends ConsumerStatefulWidget {
  /// Creates an [InvoiceBuilderScreen].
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
  late List<EditableInvoiceLine> _lines;
  bool _saving = false;
  bool _challanManuallyEdited = false;
  String? _errorText;

  bool get _isReadOnly => widget.existing?.status == InvoiceStatus.signed;

  String _selectedRailwayDivision() {
    String divFor(String? id) {
      if (id == null) return '';
      for (final PartyRecord p in widget.parties) {
        if (p.id == id) return p.railwayDivision.trim();
      }
      return '';
    }

    final String cDiv = divFor(_consigneeId);
    return cDiv.isNotEmpty ? cDiv : divFor(_receiverId);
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

    _lines = seedItems.isNotEmpty
        ? seedItems.map((InvoiceItemRecord item) {
            final (String poNo, String poDate) =
                EditableInvoiceLine.splitOrderNoDate(item.orderNoDate);
            return EditableInvoiceLine(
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
          }).toList()
        : <EditableInvoiceLine>[
            EditableInvoiceLine(isCustom: widget.products.isEmpty),
          ];
  }

  @override
  void dispose() {
    for (final TextEditingController ctrl in <TextEditingController>[
      _invDateCtrl,
      _challanNoCtrl,
      _challanDateCtrl,
      _vehicleNoCtrl,
      _supplyDtCtrl,
      _fwdRateCtrl,
      _frtCtrl,
      _gstPctCtrl,
      _packingCtrl,
      _enclosuresCtrl,
      _paymentTermsCtrl,
      _referenceCtrl,
      _dispatchedThroughCtrl,
      _destinationCtrl,
      _deliveryTermsCtrl,
      _irnCtrl,
      _ackNoCtrl,
      _ackDateCtrl,
      _signedQrCtrl,
    ]) {
      ctrl.dispose();
    }
    super.dispose();
  }

  GstCalculationResult _calculateLive() =>
      InvoiceBuilderSaveHelper.calculateLive(
        lines: _lines,
        sellerStateCode: widget.company.stateCode,
        placeOfSupply: _placeOfSupply,
        gstPctText: _gstPctCtrl.text,
        fwdMode: _fwdMode,
        fwdRateText: _fwdRateCtrl.text,
        frtText: _frtCtrl.text,
        taxTypeOverride: _taxTypeOverride,
      );

  void _onConsigneeSelected(String? id) {
    setState(() {
      _consigneeId = id;
      if (id != null) {
        for (final PartyRecord p in widget.parties) {
          if (p.id == id) {
            _placeOfSupply = p.defaultPos;
            if (p.defaultReceiverId != null) {
              _receiverId = p.defaultReceiverId;
            }
            break;
          }
        }
      }
      _syncChallanNoWithInvoicePreview();
    });
  }

  Future<void> _saveDraft() async {
    if (_isReadOnly) return;
    if (_receiverId == null || _consigneeId == null) {
      setState(() => _errorText = 'Select both Receiver and Consignee.');
      return;
    }
    if (_lines.isEmpty ||
        _lines.any((EditableInvoiceLine l) => l.effectiveDescription.isEmpty)) {
      setState(() => _errorText = 'Add at least one item with product name.');
      return;
    }

    await ref.read(appDatabaseProvider.future);
    final InvoiceRepo? invoiceRepo = ref.read(invoiceRepoProvider);
    if (invoiceRepo == null) return;

    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      final InvoiceRecord saved = await InvoiceBuilderSaveHelper.persistDraft(
        company: widget.company,
        invoiceRepo: invoiceRepo,
        productRepo: ref.read(productRepoProvider),
        existing: widget.existing,
        receiverId: _receiverId!,
        consigneeId: _consigneeId!,
        invDate: _invDateCtrl.text.trim(),
        challanNo: _challanNoCtrl.text.trim(),
        challanDate: _challanDateCtrl.text.trim(),
        vehicleNo: _vehicleNoCtrl.text.trim(),
        supplyDt: _supplyDtCtrl.text.trim(),
        placeOfSupply: _placeOfSupply,
        fwdMode: _fwdMode,
        fwdRatePaise: InvoiceBuilderSaveHelper.safePaise(_fwdRateCtrl.text),
        calc: _calculateLive(),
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
        lines: _lines,
      );
      ref.read(dataRevisionProvider.notifier).bump();
      if (mounted) {
        Navigator.of(context).pop(saved);
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _previewExisting() async {
    final InvoiceRecord? existing = widget.existing;
    if (existing == null) return;
    final BuiltInvoicePdf built = await PdfInvoiceBuilder.build(
      invoice: existing,
      items: widget.existingItems,
      includeWatermark: ref.read(invoiceWatermarkProvider),
      copyLabels: ref.read(invoiceCopyModeProvider).labels,
      roundOffToRupee: ref.read(invoiceRoundOffProvider),
    );
    if (!mounted) return;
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
    if (existing == null) return;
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
          InvoiceBuilderPartiesCard(
            receivers: receivers,
            consignees: consignees,
            receiverId: _receiverId,
            consigneeId: _consigneeId,
            receiverSnapshot: InvoiceBuilderSaveHelper.resolvePartySnapshot(
              isReadOnly: _isReadOnly,
              partyId: _receiverId,
              frozenJson: widget.existing?.receiverSnapshotJson,
              parties: widget.parties,
            ),
            consigneeSnapshot: InvoiceBuilderSaveHelper.resolvePartySnapshot(
              isReadOnly: _isReadOnly,
              partyId: _consigneeId,
              frozenJson: widget.existing?.consigneeSnapshotJson,
              parties: widget.parties,
            ),
            invDateCtrl: _invDateCtrl,
            challanNoCtrl: _challanNoCtrl,
            challanDateCtrl: _challanDateCtrl,
            vehicleNoCtrl: _vehicleNoCtrl,
            supplyDtCtrl: _supplyDtCtrl,
            placeOfSupply: _placeOfSupply,
            isReadOnly: _isReadOnly,
            onConsigneeSelected: _onConsigneeSelected,
            onReceiverSelected: (String? id) => setState(() {
              _receiverId = id;
              _syncChallanNoWithInvoicePreview();
            }),
            onChallanEdited: () => _challanManuallyEdited = true,
            onPlaceOfSupplyChanged: (String v) =>
                setState(() => _placeOfSupply = v),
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
                              setState(() => _lines.add(EditableInvoiceLine())),
                          icon: const Icon(Icons.add),
                          label: const Text('Add Line'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (int i = 0; i < _lines.length; i++)
                    InvoiceLineItemCard(
                      index: i,
                      line: _lines[i],
                      amountPaise: calc.lineAmountsPaise[i],
                      products: widget.products,
                      isReadOnly: _isReadOnly,
                      canRemove: _lines.length > 1,
                      defaultGstHint: _gstPctCtrl.text.trim(),
                      onChanged: () => setState(() {}),
                      onRemove: () => setState(() => _lines.removeAt(i)),
                      onProductSelected: (ProductRecord prod) {
                        setState(() {
                          _lines[i]
                            ..productId = prod.id
                            ..shortName = prod.shortName
                            ..specs = prod.specs
                            ..description = prod.displayName
                            ..hsnCode = prod.hsnCode
                            ..unit = prod.defaultUnit
                            ..rateText = IndianCurrency.paiseToDecimal(
                              prod.defaultRatePaise,
                            ).toString()
                            ..gstPctText = IndianCurrency.formatGstBps(
                              prod.defaultGstBps,
                            );
                          if (i == 0 || _gstPctCtrl.text.trim().isEmpty) {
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
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          InvoiceBuilderChargesCard(
            calc: calc,
            fwdMode: _fwdMode,
            taxTypeOverride: _taxTypeOverride,
            fwdRateCtrl: _fwdRateCtrl,
            frtCtrl: _frtCtrl,
            gstPctCtrl: _gstPctCtrl,
            packingCtrl: _packingCtrl,
            enclosuresCtrl: _enclosuresCtrl,
            paymentTermsCtrl: _paymentTermsCtrl,
            referenceCtrl: _referenceCtrl,
            dispatchedThroughCtrl: _dispatchedThroughCtrl,
            destinationCtrl: _destinationCtrl,
            deliveryTermsCtrl: _deliveryTermsCtrl,
            irnCtrl: _irnCtrl,
            ackNoCtrl: _ackNoCtrl,
            ackDateCtrl: _ackDateCtrl,
            signedQrCtrl: _signedQrCtrl,
            isReadOnly: _isReadOnly,
            onFwdModeChanged: (FwdMode m) => setState(() => _fwdMode = m),
            onTaxTypeOverrideChanged: (TaxType? t) =>
                setState(() => _taxTypeOverride = t),
            onRecalculate: () => setState(() {}),
          ),
        ],
      ),
    );
  }
}
