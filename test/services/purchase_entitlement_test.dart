// T-261206-139: 안드로이드 결제 대기(pending) 구매는 돈을 내기 전이라 광고를 지우지
// 않는다. 나눠요(dutch_pay_calculator) test/services/purchase_entitlement_test.dart 를
// 옮겼다 (T-261206-111).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yakmukja/services/iap_service.dart';
import 'package:yakmukja/services/purchase_entitlement.dart';

/// isAvailable·purchaseStream·restorePurchases·completePurchase 만 흉내 내는 가짜
/// 스토어. 나머지 멤버는 부르면 noSuchMethod 로 실패한다.
class _FakeIap implements InAppPurchase {
  final List<PurchaseDetails> completed = [];
  final StreamController<List<PurchaseDetails>> _controller =
      StreamController<List<PurchaseDetails>>.broadcast();

  void emit(List<PurchaseDetails> purchases) => _controller.add(purchases);

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => _controller.stream;

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<void> restorePurchases({String? applicationUserName}) async {}

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    completed.add(purchase);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 스트림 이벤트 → 비동기 처리(_onPurchaseUpdated) 가 끝날 때까지 이벤트 큐를 비운다.
Future<void> _flush() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// 안드로이드 구매 갱신 꼴. restorePurchases 는 상태를 restored 로 덮어쓴다
/// (in_app_purchase_android 0.5.0 in_app_purchase_android_platform.dart:262-265).
GooglePlayPurchaseDetails androidPurchase({
  required PurchaseStateWrapper playState,
  required PurchaseStatus status,
}) {
  final details = GooglePlayPurchaseDetails.fromPurchase(
    PurchaseWrapper(
      orderId: 'GPA.0000',
      packageName: 'com.ssamssae.yakmukja',
      purchaseTime: 0,
      purchaseToken: 'token',
      signature: 'signature',
      products: const ['remove_ads'],
      isAutoRenewing: false,
      originalJson: '{}',
      isAcknowledged: false,
      purchaseState: playState,
    ),
  ).single;
  details.status = status;
  return details;
}

/// iOS 꼴 — 플랫폼 정보가 없는 일반 PurchaseDetails.
PurchaseDetails plainPurchase(PurchaseStatus status) => PurchaseDetails(
  productID: 'remove_ads',
  verificationData: PurchaseVerificationData(
    localVerificationData: '',
    serverVerificationData: '',
    source: 'test',
  ),
  transactionDate: null,
  status: status,
);

void main() {
  test('android restored but payment still pending does not remove ads', () {
    expect(
      grantsRemoveAds(
        androidPurchase(
          playState: PurchaseStateWrapper.pending,
          status: PurchaseStatus.restored,
        ),
      ),
      isFalse,
    );
  });

  test('android restored and paid removes ads', () {
    expect(
      grantsRemoveAds(
        androidPurchase(
          playState: PurchaseStateWrapper.purchased,
          status: PurchaseStatus.restored,
        ),
      ),
      isTrue,
    );
  });

  test('android purchased and paid removes ads', () {
    expect(
      grantsRemoveAds(
        androidPurchase(
          playState: PurchaseStateWrapper.purchased,
          status: PurchaseStatus.purchased,
        ),
      ),
      isTrue,
    );
  });

  test('plain (iOS) restored purchase removes ads', () {
    expect(grantsRemoveAds(plainPurchase(PurchaseStatus.restored)), isTrue);
  });

  test('pending, error and canceled statuses never remove ads', () {
    for (final status in [
      PurchaseStatus.pending,
      PurchaseStatus.error,
      PurchaseStatus.canceled,
    ]) {
      expect(
        grantsRemoveAds(plainPurchase(status)),
        isFalse,
        reason: '$status',
      );
      expect(
        grantsRemoveAds(
          androidPurchase(
            playState: PurchaseStateWrapper.purchased,
            status: status,
          ),
        ),
        isFalse,
        reason: 'android $status',
      );
    }
  });

  group('IapService 구매 갱신', () {
    late _FakeIap fake;

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      IapService.resetForTest();
      fake = _FakeIap();
      IapService.debugSetIap(fake);
      await IapService.init();
    });

    tearDown(IapService.resetForTest);

    test('android pending purchase reported as restored: no ads removal, '
        'no completePurchase', () async {
      fake.emit([
        androidPurchase(
          playState: PurchaseStateWrapper.pending,
          status: PurchaseStatus.restored,
        ),
      ]);
      await _flush();

      expect(IapService.adsRemoved.value, isFalse);
      expect(fake.completed, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('iap_ads_removed'), isNull);
    });

    test('android payment finished later arrives as purchased: ads removed '
        'and purchase completed', () async {
      fake.emit([
        androidPurchase(
          playState: PurchaseStateWrapper.pending,
          status: PurchaseStatus.restored,
        ),
      ]);
      await _flush();
      expect(IapService.adsRemoved.value, isFalse);

      fake.emit([
        androidPurchase(
          playState: PurchaseStateWrapper.purchased,
          status: PurchaseStatus.purchased,
        ),
      ]);
      await _flush();

      expect(IapService.adsRemoved.value, isTrue);
      expect(fake.completed, hasLength(1));
    });
  });
}
