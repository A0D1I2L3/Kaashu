import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/upiParser.dart';
import 'package:budget/struct/upiOcr.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/globalLoadingProgress.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

const MethodChannel upiMethodChannel = MethodChannel("kashu.upi");

/// Registers a callback that fires when the Android share sheet hands over a
/// new UPI image while the app is already running (native `onNewIntent`).
void initUpiShareListener(Future<void> Function() onShared) {
  upiMethodChannel.setMethodCallHandler((call) async {
    if (call.method == "onUpiImageShared") {
      await onShared();
    }
  });
}

/// Picks an image from the gallery and returns its path, or null if cancelled.
Future<String?> pickUpiScreenshotPath() async {
  final XFile? image =
      await ImagePicker().pickImage(source: ImageSource.gallery);
  return image?.path;
}

/// Runs the full OCR pipeline (validation → preprocessing → PP-OCR v5) on the
/// given image and returns the structured result.
Future<UpiOcrResult> recognizeTextInImage(String imagePath) {
  return recognizeUpiScreenshot(imagePath);
}

/// Scans a UPI payment screenshot (either picked from the gallery or shared
/// into the app), parses the details and offers to add a transaction.
///
/// When [onParsed] is provided (e.g. from within the add-transaction form), the
/// callback fills the caller's own fields instead of showing the result sheet.
Future<void> scanUpiScreenshot(BuildContext context,
    {String? imagePath, Future<void> Function(UPITransaction)? onParsed}) async {
  String? path = imagePath;
  if (path == null) {
    path = await pickUpiScreenshotPath();
    if (path == null) return; // User cancelled
  }

  UPITransaction? parsed;
  String? error;

  // Show a visible loading spinner while OCR runs (model inference takes a
  // few seconds and is otherwise invisible on screen).
  loadingIndeterminateKey.currentState?.setVisibility(true);
  openLoadingPopup(context);
  // Yield to the rendering pipeline so the spinner is actually painted before
  // heavy synchronous image work on the main isolate blocks the thread.
  await Future.delayed(Duration.zero);

  final scanSw = Stopwatch()..start();
  try {
    final UpiOcrResult ocrResult = await recognizeTextInImage(path);
    final String ocrText = ocrResult.rawText;
    print("[UpiScan] OCR text: " + ocrText.replaceAll("\n", " \\n "));
    if (ocrText.trim().isEmpty) {
      error = "upi-scan-failed-description".tr();
    } else {
      parsed = parseUPITransaction(ocrResult.rawText);
      print("[UpiScan] Parsed: amount=${parsed?.amount} merchant=${parsed?.merchant} "
          "upiId=${parsed?.upiId} isIncome=${parsed?.isIncome} "
          "dateTime=${parsed?.dateTime} upiRef=${parsed?.upiRef}");
      if (parsed == null) {
        error = "upi-scan-failed-description".tr();
      }
    }
  } catch (e) {
    error = "upi-scan-failed-description".tr();
    print("Error scanning UPI screenshot: " + e.toString());
  } finally {
    print("[UpiScan] Full pipeline: ${scanSw.elapsedMilliseconds}ms");
    loadingIndeterminateKey.currentState?.setVisibility(false);
  }

  if (context.mounted) {
    popRoute(context);
  }

  if (!context.mounted) return;

  if (error != null) {
    await openPopup(
      context,
      icon: appStateSettings["outlinedIcons"]
          ? Icons.document_scanner_outlined
          : Icons.document_scanner_rounded,
      title: "upi-scan-failed".tr(),
      description: error,
      onCancel: () => popRoute(context),
      onCancelLabel: "close".tr(),
      onSubmit: () => popRoute(context),
      onSubmitLabel: "ok".tr(),
    );
    return;
  }

  if (onParsed != null) {
    await onParsed(parsed!);
    return;
  }

  await showUpiResultBottomSheet(context, parsed!);
}

/// Shows the parsed UPI details and lets the user add a transaction.
Future<void> showUpiResultBottomSheet(
    BuildContext context, UPITransaction upi) async {
  final String amountString = convertToMoney(
    Provider.of<AllWallets>(context),
    upi.amount,
  );

  Widget detailsRow(String label, String value) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: TextFont(
              text: label,
              fontSize: 14,
              textColor:
                  Theme.of(context).colorScheme.onSurface.withOpacity(0.6),
            ),
          ),
          Expanded(
            flex: 3,
            child: TextFont(
              text: value,
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  final String merchant = upi.merchantDisplayName ?? "—";
  final String direction =
      upi.isIncome ? "upi-type-income".tr() : "upi-type-expense".tr();
  final String dateString = upi.dateTime == null
      ? "—"
      : DateFormat("d MMM yyyy, h:mm a").format(upi.dateTime!);

  await openBottomSheet(
    context,
    PopupFramework(
      icon: Icon(appStateSettings["outlinedIcons"]
          ? Icons.document_scanner_outlined
          : Icons.document_scanner_rounded),
      title: "upi-scan-result".tr(),
      customSubtitleWidget: TextFont(
        text: "upi-scan-result-description".tr(),
        fontSize: 14,
        maxLines: 5,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          detailsRow("upi-amount".tr(), amountString),
          detailsRow("upi-merchant".tr(), merchant),
          if (upi.dateTime != null) detailsRow("upi-date".tr(), dateString),
          detailsRow("upi-type".tr(), direction),
          if (upi.upiRef != null) detailsRow("upi-ref".tr(), upi.upiRef!),
          SizedBox(height: 10),
          Button(
            label: "upi-add-transaction".tr(),
            icon: appStateSettings["outlinedIcons"]
                ? Icons.add_outlined
                : Icons.add_rounded,
            onTap: () async {
              popRoute(context);
              await pushRoute(
                context,
                AddTransactionPage(
                  routesToPopAfterDelete: RoutesToPopAfterDelete.None,
                  selectedAmount: upi.amount,
                  selectedIncome: upi.isIncome,
                  selectedTitle: upi.merchantDisplayName,
                  selectedNotes: upi.note,
                  selectedDate: upi.dateTime,
                ),
              );
            },
          ),
        ],
      ),
    ),
  );
}

/// Reads a pending shared UPI screenshot path handed over by the Android
/// share sheet (ACTION_SEND) without consuming it.
Future<String?> getPendingSharedUpiImage() async {
  try {
    final String? path =
        await upiMethodChannel.invokeMethod<String>("getPendingSharedUpiImage");
    return path;
  } catch (e) {
    return null;
  }
}

/// Marks a shared UPI screenshot as handled, so it is not scanned again on the
/// next resume. Only clears [path] when it is still the pending image, so a
/// newer share is never dropped.
Future<void> clearPendingSharedUpiImage(String path) async {
  try {
    await upiMethodChannel.invokeMethod<void>(
      "clearPendingSharedUpiImage",
      <String, dynamic>{"path": path},
    );
  } catch (e) {
    print("[UpiScan] Failed to clear pending shared image: $e");
  }
}

/// Guards [handlePendingSharedUpiImage] against re-entry. A share triggers
/// both the native `onNewIntent` callback and an app resume, and a second run
/// would open a second loading dialog and pop the first run's route.
bool _handlingSharedUpiImage = false;

/// Called after the app has loaded (and on resume) to handle a UPI screenshot
/// that was shared into the app via the Android share sheet. Parses the image
/// and opens the add-transaction form pre-filled with the detected details.
Future<void> handlePendingSharedUpiImage(BuildContext? context) async {
  if (_handlingSharedUpiImage) return;
  final BuildContext? resolvedContext = context ?? navigatorKey.currentContext;
  if (resolvedContext == null) return;
  print("[UpiScan] handlePendingSharedUpiImage: "
      "scan-on-share=${appStateSettings["scan-upi-on-share"]} "
      "onboarded=${appStateSettings["hasOnboarded"]}");
  if (appStateSettings["scan-upi-on-share"] != true) return;
  if (appStateSettings["hasOnboarded"] != true) return;

  _handlingSharedUpiImage = true;
  try {
    while (true) {
      final String? path = await getPendingSharedUpiImage();
      print("[UpiScan] pending path: $path");
      if (path == null) break;

      try {
        await scanUpiScreenshot(
          resolvedContext,
          imagePath: path,
          onParsed: (upi) async {
            await pushRoute(
              resolvedContext,
              AddTransactionPage(
                routesToPopAfterDelete: RoutesToPopAfterDelete.None,
                selectedAmount: upi.amount,
                selectedIncome: upi.isIncome,
                selectedTitle: upi.merchantDisplayName,
                selectedNotes: upi.note,
                selectedDate: upi.dateTime,
              ),
            );
          },
        );
        // The scan either opened the result or showed an error to the user;
        // in both cases this image has been dealt with.
        await clearPendingSharedUpiImage(path);
      } catch (e) {
        // Keep the image pending so the next resume retries it instead of
        // making the user share it again.
        print("[UpiScan] Shared UPI scan failed, retrying on next resume: $e");
        break;
      }

      // A newer share may have replaced the pending image while we scanned.
      final String? next = await getPendingSharedUpiImage();
      if (next == null || next == path) break;
    }
  } finally {
    _handlingSharedUpiImage = false;
  }
}
