import 'package:flutter/services.dart';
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
import 'widgets/invoice_builder_controllers.dart';
import 'widgets/invoice_builder_lines_card.dart';
import 'widgets/invoice_builder_parties_card.dart';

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
  late final InvoiceBuilderControllers _c;

  String? _receiverId;
  String? _consigneeId;
  late String _placeOfSupply;
  FwdMode _fwdMode = FwdMode.perUnit;
  TaxType? _taxTypeOverride;
  late List<EditableInvoiceLine> _lines;
  bool _saving = false;
  bool _dirty = false;
  bool _allowPop = false;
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
      _c.challanNo.text = _previewInvoiceNo();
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

    _challanManuallyEdited = inv != null;
    _fwdMode = seed?.fwdMode == 'FLAT' ? FwdMode.flat : FwdMode.perUnit;
    _c = InvoiceBuilderControllers(
      company: widget.company,
      inv: inv,
      seed: seed,
      initialChallanNo: inv?.challanNo ?? _previewInvoiceNo(),
    );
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
              rateText: IndianCurrency.paiseToDecimal(item.ratePaise)
                  .toString(),
              gstPctText: item.gstBps == null
                  ? ''
                  : IndianCurrency.formatGstBps(item.gstBps!),
            );
          }).toList()
        : <EditableInvoiceLine>[
            EditableInvoiceLine(isCustom: widget.products.isEmpty),
          ];

    if (!_isReadOnly) {
      _c.addDirtyListener(_markDirty);
    }
  }

  void _markDirty() {
    if (!_dirty && !_isReadOnly) {
      _dirty = true;
    }
  }

  Future<void> _confirmDiscard() async {
    if (await showDiscardInvoiceDraftDialog(context) && mounted) {
      setState(() => _allowPop = true);
      Navigator.of(context).pop();
    }
  }

  void _resetAllLinesToMaster() {
    setState(() {
      if (InvoiceBuilderSaveHelper.resetLinesToMaster(
        _lines,
        widget.products,
      )) {
        _dirty = true;
      }
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  GstCalculationResult _calculateLive() =>
      InvoiceBuilderSaveHelper.calculateLive(
        lines: _lines,
        sellerStateCode: widget.company.stateCode,
        placeOfSupply: _placeOfSupply,
        gstPctText: _c.gstPct.text,
        fwdMode: _fwdMode,
        fwdRateText: _c.fwdRate.text,
        frtText: _c.frt.text,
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
        invDate: _c.invDate.text.trim(),
        challanNo: _c.challanNo.text.trim(),
        challanDate: _c.challanDate.text.trim(),
        vehicleNo: _c.vehicleNo.text.trim(),
        supplyDt: _c.supplyDt.text.trim(),
        placeOfSupply: _placeOfSupply,
        fwdMode: _fwdMode,
        fwdRatePaise: InvoiceBuilderSaveHelper.safePaise(_c.fwdRate.text),
        calc: _calculateLive(),
        packingNote: _c.packing.text.trim(),
        enclosures: _c.enclosures.text.trim(),
        paymentTerms: _c.paymentTerms.text.trim(),
        referenceNoDate: _c.reference.text.trim(),
        dispatchedThrough: _c.dispatchedThrough.text.trim(),
        destination: _c.destination.text.trim(),
        deliveryTerms: _c.deliveryTerms.text.trim(),
        irn: _c.irn.text.trim(),
        ackNo: _c.ackNo.text.trim(),
        ackDate: _c.ackDate.text.trim(),
        signedQrCode: _c.signedQr.text.trim(),
        lines: _lines,
      );
      ref.read(dataRevisionProvider.notifier).bump();
      if (mounted) {
        _dirty = false;
        _allowPop = true;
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

    final int mismatchedCount = _isReadOnly
        ? 0
        : InvoiceBuilderSaveHelper.countMismatchedMasterLines(
            _lines,
            widget.products,
          );

    return PopScope<Object?>(
      canPop: _isReadOnly || !_dirty || _allowPop,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) _confirmDiscard();
      },
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          if (!_isReadOnly)
            const SingleActivator(LogicalKeyboardKey.keyS, control: true): () {
              if (!_saving) _saveDraft();
            },
          if (widget.existing != null)
            const SingleActivator(LogicalKeyboardKey.keyP, control: true):
                _previewExisting,
        },
        child: Scaffold(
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
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.error,
                    ),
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
                consigneeSnapshot:
                    InvoiceBuilderSaveHelper.resolvePartySnapshot(
                      isReadOnly: _isReadOnly,
                      partyId: _consigneeId,
                      frozenJson: widget.existing?.consigneeSnapshotJson,
                      parties: widget.parties,
                    ),
                invDateCtrl: _c.invDate,
                challanNoCtrl: _c.challanNo,
                challanDateCtrl: _c.challanDate,
                vehicleNoCtrl: _c.vehicleNo,
                supplyDtCtrl: _c.supplyDt,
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
              InvoiceBuilderLinesCard(
                lines: _lines,
                lineAmountsPaise: calc.lineAmountsPaise,
                products: widget.products,
                isReadOnly: _isReadOnly,
                mismatchedCount: mismatchedCount,
                defaultGstHint: _c.gstPct.text.trim(),
                onResetAllToMaster: _resetAllLinesToMaster,
                onAddLine: () => setState(() {
                  _dirty = true;
                  _lines.add(EditableInvoiceLine());
                }),
                onChanged: () => setState(_markDirty),
                onRemoveLine: (int i) => setState(() {
                  _dirty = true;
                  _lines.removeAt(i);
                }),
                onProductSelected: (int i, ProductRecord prod) {
                  setState(() {
                    _dirty = true;
                    _lines[i]
                      ..productId = prod.id
                      ..selectionNonce += 1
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
                    if (i == 0 || _c.gstPct.text.trim().isEmpty) {
                      _c.gstPct.text = IndianCurrency.formatGstBps(
                        prod.defaultGstBps,
                      );
                    }
                    if (prod.defaultFwdPaise > 0) {
                      _c.fwdRate.text = IndianCurrency.paiseToDecimal(
                        prod.defaultFwdPaise,
                      ).toString();
                    }
                  });
                },
              ),
              const SizedBox(height: 16),
              InvoiceBuilderChargesCard(
                calc: calc,
                fwdMode: _fwdMode,
                taxTypeOverride: _taxTypeOverride,
                fwdRateCtrl: _c.fwdRate,
                frtCtrl: _c.frt,
                gstPctCtrl: _c.gstPct,
                packingCtrl: _c.packing,
                enclosuresCtrl: _c.enclosures,
                paymentTermsCtrl: _c.paymentTerms,
                referenceCtrl: _c.reference,
                dispatchedThroughCtrl: _c.dispatchedThrough,
                destinationCtrl: _c.destination,
                deliveryTermsCtrl: _c.deliveryTerms,
                irnCtrl: _c.irn,
                ackNoCtrl: _c.ackNo,
                ackDateCtrl: _c.ackDate,
                signedQrCtrl: _c.signedQr,
                isReadOnly: _isReadOnly,
                onFwdModeChanged: (FwdMode m) => setState(() {
                  _dirty = true;
                  _fwdMode = m;
                }),
                onTaxTypeOverrideChanged: (TaxType? t) => setState(() {
                  _dirty = true;
                  _taxTypeOverride = t;
                }),
                onRecalculate: () => setState(_markDirty),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
