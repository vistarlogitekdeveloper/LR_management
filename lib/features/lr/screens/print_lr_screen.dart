import '../../../shared/widgets/loading_shimmer.dart';
import '../../../core/theme/glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';

import '../../../shared/widgets/app_button.dart';
import '../../admin/providers/system_config_provider.dart';
import '../../masters/widgets/master_actions.dart';
import '../../shell/widgets/app_topbar.dart';
import '../providers/lr_providers.dart';
import '../widgets/lr_slip_pdf.dart';

class PrintLrScreen extends ConsumerStatefulWidget {
  final String id;
  const PrintLrScreen({super.key, required this.id});

  @override
  ConsumerState<PrintLrScreen> createState() => _PrintLrScreenState();
}

class _PrintLrScreenState extends ConsumerState<PrintLrScreen> {
  bool _printing = false;

  @override
  Widget build(BuildContext context) {
    final asyncLr = ref.watch(lrDetailProvider(widget.id));
    final cfg = ref.watch(systemConfigProvider);

    final company = LrSlipCompany(
      name: cfg.companyName,
      tagline: cfg.companyTagline,
      address: cfg.companyAddress,
      gstin: cfg.companyGstin,
    );

    return asyncLr.when(
      loading: () => const Scaffold(
        backgroundColor: Colors.transparent,
        body: Column(
          children: [
            AppTopbar(title: 'Print LR'),
            Expanded(child: PageSkeleton(shape: SkeletonShape.document)),
          ],
        ),
      ),
      error: (e, _) => Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(MasterActions.messageFor(e)),
              const SizedBox(height: 16),
              AppButton(label: 'Back', onPressed: () => context.go('/lrs')),
            ],
          ),
        ),
      ),
      data: (lr) {
        // Print is available for any saved LR — it does not require the LR to
        // have been sent for payment first.
        Future<void> doPrint() async {
          if (_printing) return;
          setState(() => _printing = true);
          final messenger = ScaffoldMessenger.of(context);
          try {
            await Printing.layoutPdf(
              name: 'LR_${lr.number}.pdf',
              onLayout: (format) =>
                  buildLrSlipPdf(lr: lr, company: company, pageFormat: format),
            );
          } catch (e) {
            messenger.showSnackBar(
              SnackBar(content: Text(MasterActions.messageFor(e))),
            );
          } finally {
            if (mounted) setState(() => _printing = false);
          }
        }

        return Scaffold(
          backgroundColor: Colors.transparent,
          body: Column(
            children: [
              AppTopbar(
                title: 'Print LR ${lr.number}',
                subtitle: 'Goods Consignment Note',
                actions: [
                  AppButton(
                    label: 'Back',
                    kind: BtnKind.ghost,
                    icon: Icons.arrow_back_outlined,
                    onPressed: () => context.go('/lrs/${lr.id}'),
                  ),
                  AppButton(
                    label: _printing ? 'Preparing…' : 'Print',
                    icon: Icons.print_outlined,
                    loading: _printing,
                    onPressed: doPrint,
                  ),
                ],
              ),
              Expanded(
                child: PdfPreview(
                  build: (format) => buildLrSlipPdf(
                    lr: lr,
                    company: company,
                    pageFormat: format,
                  ),
                  useActions: false,
                  canChangeOrientation: false,
                  canChangePageFormat: false,
                  canDebug: false,
                  scrollViewDecoration: const BoxDecoration(color: Glass.tile),
                  loadingWidget: const PageSkeleton(
                    shape: SkeletonShape.document,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
