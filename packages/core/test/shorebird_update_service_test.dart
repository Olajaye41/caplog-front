import 'package:flutter_test/flutter_test.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:core/app_update/shorebird_update_service.dart';

class FakeShorebirdUpdater implements ShorebirdUpdater {
  FakeShorebirdUpdater({
    this.isAvailable = true,
    this.currentPatch,
    this.nextPatch,
    this.statusToReturn = UpdateStatus.upToDate,
    this.shouldThrowOnUpdate = false,
  });

  @override
  final bool isAvailable;

  Patch? currentPatch;
  Patch? nextPatch;
  UpdateStatus statusToReturn;
  bool shouldThrowOnUpdate;
  bool updateCalled = false;

  @override
  Future<Patch?> readCurrentPatch() async => currentPatch;

  @override
  Future<Patch?> readNextPatch() async => nextPatch;

  @override
  Future<UpdateStatus> checkForUpdate({UpdateTrack? track}) async => statusToReturn;

  @override
  Future<void> update({UpdateTrack? track}) async {
    updateCalled = true;
    if (shouldThrowOnUpdate) {
      throw const UpdateException(
        message: 'Download failed',
        reason: UpdateFailureReason.downloadFailed,
      );
    }
    currentPatch = nextPatch ?? const Patch(number: 2);
  }
}

void main() {
  group('ShorebirdUpdateService', () {
    test('handles unavailable updater gracefully', () async {
      final fake = FakeShorebirdUpdater(isAvailable: false);
      final service = ShorebirdUpdateService(updater: fake);

      expect(service.isAvailable, isFalse);
      expect(await service.readCurrentPatchNumber(), isNull);
      expect(await service.readNextPatchNumber(), isNull);
      expect(await service.checkForUpdate(), equals(UpdateStatus.unavailable));
      expect(await service.downloadPatch(), isFalse);

      final result = await service.checkAndDownloadUpdate();
      expect(result.type, equals(ShorebirdResultType.unavailable));
      expect(result.isSuccess, isFalse);
    });

    test('reports up-to-date when no patches are pending', () async {
      final fake = FakeShorebirdUpdater(
        isAvailable: true,
        currentPatch: const Patch(number: 1),
        statusToReturn: UpdateStatus.upToDate,
      );
      final service = ShorebirdUpdateService(updater: fake);

      expect(service.isAvailable, isTrue);
      expect(await service.readCurrentPatchNumber(), equals(1));

      final result = await service.checkAndDownloadUpdate();
      expect(result.type, equals(ShorebirdResultType.upToDate));
      expect(result.currentPatch, equals(1));
      expect(result.isSuccess, isTrue);
      expect(fake.updateCalled, isFalse);
    });

    test('downloads and applies patch when outdated', () async {
      final fake = FakeShorebirdUpdater(
        isAvailable: true,
        currentPatch: const Patch(number: 1),
        nextPatch: const Patch(number: 2),
        statusToReturn: UpdateStatus.outdated,
      );
      final service = ShorebirdUpdateService(updater: fake);

      final result = await service.checkAndDownloadUpdate();
      expect(fake.updateCalled, isTrue);
      expect(result.type, equals(ShorebirdResultType.patchDownloaded));
      expect(result.currentPatch, equals(1));
      expect(result.isSuccess, isTrue);
    });

    test('reports restartRequired when update is staged', () async {
      final fake = FakeShorebirdUpdater(
        isAvailable: true,
        currentPatch: const Patch(number: 1),
        nextPatch: const Patch(number: 2),
        statusToReturn: UpdateStatus.restartRequired,
      );
      final service = ShorebirdUpdateService(updater: fake);

      final result = await service.checkAndDownloadUpdate();
      expect(result.type, equals(ShorebirdResultType.restartRequired));
      expect(result.currentPatch, equals(1));
      expect(result.nextPatch, equals(2));
      expect(result.isSuccess, isTrue);
      expect(fake.updateCalled, isFalse);
    });

    test('handles update exception safely', () async {
      final fake = FakeShorebirdUpdater(
        isAvailable: true,
        currentPatch: const Patch(number: 1),
        statusToReturn: UpdateStatus.outdated,
        shouldThrowOnUpdate: true,
      );
      final service = ShorebirdUpdateService(updater: fake);

      final result = await service.checkAndDownloadUpdate();
      expect(fake.updateCalled, isTrue);
      expect(result.type, equals(ShorebirdResultType.error));
      expect(result.isSuccess, isFalse);
    });
  });
}
