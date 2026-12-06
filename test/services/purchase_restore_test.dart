// T-261206-115: 「구매 복원」 은 요청을 보낸 것만으로 성공이 아니다. 결과를 받은 뒤에
// 4갈래(되살림·내역 없음·연결 불가·확인 실패) 중 하나로 안내해야 한다.
// 나눠요(dutch_pay_calculator) test/purchase_restore_test.dart 를 옮겼다 (T-261203-144).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:yakmukja/services/purchase_restore.dart';

PurchaseDetails purchase(String id, PurchaseStatus status) => PurchaseDetails(
  productID: id,
  verificationData: PurchaseVerificationData(
    localVerificationData: '',
    serverVerificationData: '',
    source: 'test',
  ),
  transactionDate: null,
  status: status,
);

void main() {
  late StreamController<List<PurchaseDetails>> stream;
  setUp(() => stream = StreamController<List<PurchaseDetails>>.broadcast());
  tearDown(() => stream.close());
  Future<RestoreResult> run(
    Future<void> Function() request, {
    bool available = true,
  }) => restorePurchase(
    productId: 'remove_ads',
    purchases: stream.stream,
    isAvailable: () async => available,
    requestRestore: request,
    timeout: const Duration(milliseconds: 20),
    resultGrace: const Duration(milliseconds: 20),
  );
  test('4갈래 안내 문구는 약먹자 말투다', () {
    expect(RestoreResult.restored.message, '광고 제거를 되살렸어요');
    expect(RestoreResult.noPurchases.message, '되살릴 구매가 없어요');
    expect(
      RestoreResult.unavailable.message,
      '스토어에 연결할 수 없어요. 잠시 후 다시 시도해주세요.',
    );
    expect(
      RestoreResult.failed.message,
      '구매 복원을 확인하지 못했어요. 잠시 후 다시 시도해주세요.',
    );
  });
  test('empty store history is not success', () async {
    expect(
      await run(() async {
        stream.add([]);
      }),
      RestoreResult.noPurchases,
    );
  });
  test('matching restored entitlement is success', () async {
    expect(
      await run(() async {
        stream.add([purchase('remove_ads', PurchaseStatus.restored)]);
      }),
      RestoreResult.restored,
    );
  });
  test('different product does not restore ad removal', () async {
    expect(
      await run(() async {
        stream.add([purchase('other', PurchaseStatus.restored)]);
      }),
      RestoreResult.noPurchases,
    );
  });
  test('unavailable store does not send request or report success', () async {
    expect(
      await run(() async {
        fail('must not request');
      }, available: false),
      RestoreResult.unavailable,
    );
  });
  test('request exception is failure', () async {
    expect(
      await run(() async {
        throw StateError('offline');
      }),
      RestoreResult.failed,
    );
  });
  test('stream error is failure', () async {
    expect(
      await run(() async {
        stream.addError(StateError('offline'));
      }),
      RestoreResult.failed,
    );
  });
  // iOS StoreKit2: 복원할 구매가 없으면 결과 목록 없이 요청만 정상 종료한다
  // (in_app_purchase_storekit 0.4.10 InAppPurchasePlugin+StoreKit2.swift restorePurchases).
  // 성공도 아니고 실패도 아니며, 「복원할 내역 없음」이다 (T-261203-144).
  test('request completion without any result is empty history', () async {
    expect(await run(() async {}), RestoreResult.noPurchases);
  });
  test(
    'silent completion answers after the short grace, not the long timeout',
    () async {
      final watch = Stopwatch()..start();
      final result = await restorePurchase(
        productId: 'remove_ads',
        purchases: stream.stream,
        isAvailable: () async => true,
        requestRestore: () async {},
        timeout: const Duration(seconds: 30),
        resultGrace: const Duration(milliseconds: 50),
      );
      watch.stop();
      expect(result, RestoreResult.noPurchases);
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    },
  );
  test('result arriving after request completion is still counted', () async {
    // StoreKit2 는 결과를 MainActor 작업으로 따로 보내 요청 응답보다 늦을 수 있다.
    expect(
      await restorePurchase(
        productId: 'remove_ads',
        purchases: stream.stream,
        isAvailable: () async => true,
        requestRestore: () async {
          Timer(
            const Duration(milliseconds: 5),
            () => stream.add([purchase('remove_ads', PurchaseStatus.restored)]),
          );
        },
        timeout: const Duration(seconds: 1),
        resultGrace: const Duration(seconds: 1),
      ),
      RestoreResult.restored,
    );
  });
  test('pending purchase is not restore success', () async {
    expect(
      await run(() async {
        stream.add([purchase('remove_ads', PurchaseStatus.pending)]);
      }),
      RestoreResult.failed,
    );
  });
  test('restore waits for asynchronous result', () async {
    expect(
      await run(() async {
        Timer(
          const Duration(milliseconds: 1),
          () => stream.add([purchase('remove_ads', PurchaseStatus.restored)]),
        );
      }),
      RestoreResult.restored,
    );
    expect(stream.hasListener, isFalse);
  });
  test('request failure wins over an earlier restored event', () async {
    expect(
      await run(() async {
        stream.add([purchase('remove_ads', PurchaseStatus.restored)]);
        throw StateError('partial failure');
      }),
      RestoreResult.failed,
    );
  });
  test('multiple batches retain a matching entitlement', () async {
    expect(
      await run(() async {
        stream.add([purchase('other', PurchaseStatus.restored)]);
        await Future<void>.delayed(Duration.zero);
        stream.add([purchase('remove_ads', PurchaseStatus.restored)]);
      }),
      RestoreResult.restored,
    );
  });
}
