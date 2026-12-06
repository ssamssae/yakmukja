// T-261206-101: 앱을 켤 때 스토어 연결이 안 돼도 구매 결과 스트림을 먼저 구독해야 한다.
// 고치기 전에는 isAvailable() 이 false 면 init() 이 구독 전에 끝나, 같은 실행 안에서 산
// 「광고 제거」 결과가 버려졌다(adsRemoved 그대로 · completePurchase 안 불림).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yakmukja/services/iap_service.dart';
import 'package:yakmukja/services/purchase_restore.dart';

/// isAvailable·purchaseStream·restorePurchases·completePurchase·queryProductDetails 만
/// 흉내 내는 가짜 스토어. 나머지 멤버는 부르면 noSuchMethod 로 실패한다.
class _FakeIap implements InAppPurchase {
  _FakeIap({required this.available});

  bool available;
  int restoreCalls = 0;
  int activeListeners = 0;
  final List<PurchaseDetails> completed = [];
  final StreamController<List<PurchaseDetails>> _controller =
      StreamController<List<PurchaseDetails>>.broadcast();

  void emit(List<PurchaseDetails> purchases) => _controller.add(purchases);

  @override
  Stream<List<PurchaseDetails>> get purchaseStream =>
      Stream<List<PurchaseDetails>>.multi((sink) {
        activeListeners++;
        final sub = _controller.stream.listen(
          sink.add,
          onError: sink.addError,
          onDone: sink.close,
        );
        sink.onCancel = () {
          activeListeners--;
          return sub.cancel();
        };
      });

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<void> restorePurchases({String? applicationUserName}) async {
    restoreCalls++;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    completed.add(purchase);
  }

  @override
  Future<ProductDetailsResponse> queryProductDetails(
    Set<String> identifiers,
  ) async =>
      ProductDetailsResponse(
        productDetails: const [],
        notFoundIDs: identifiers.toList(),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PurchaseDetails _removeAdsPurchased() => PurchaseDetails(
      purchaseID: 'p-1',
      productID: IapService.removeAdsProductId,
      verificationData: PurchaseVerificationData(
        localVerificationData: '',
        serverVerificationData: '',
        source: 'test',
      ),
      transactionDate: '0',
      status: PurchaseStatus.purchased,
    )..pendingCompletePurchase = true;

/// 스트림 이벤트 → 비동기 처리(_onPurchaseUpdated) 가 끝날 때까지 이벤트 큐를 비운다.
Future<void> _flush() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    IapService.resetForTest();
  });

  tearDown(IapService.resetForTest);

  test('① 켤 때 스토어 연결 안 됨 → 같은 실행 안의 구매 결과가 광고 제거·구매 마무리로 이어진다',
      () async {
    final fake = _FakeIap(available: false);
    IapService.debugSetIap(fake);

    await IapService.init();
    // 켤 때 복원은 연결될 때만 한다.
    expect(fake.restoreCalls, 0);

    // 같은 실행 안에서 스토어가 돌아와 결제가 끝나고 결과가 스트림으로 온다.
    fake.available = true;
    fake.emit([_removeAdsPurchased()]);
    await _flush();

    expect(IapService.adsRemoved.value, isTrue);
    expect(fake.completed, hasLength(1));
    expect(fake.completed.single.productID, IapService.removeAdsProductId);
  });

  test('② 켤 때 연결됨 → 구독 1개 · 켤 때 복원 1번', () async {
    final fake = _FakeIap(available: true);
    IapService.debugSetIap(fake);

    await IapService.init();

    expect(fake.activeListeners, 1);
    expect(fake.restoreCalls, 1);
  });

  test('③ restorePurchases·buyRemoveAds 를 여러 번 불러도 구독은 1개', () async {
    final fake = _FakeIap(available: true);
    IapService.debugSetIap(fake);

    expect(await IapService.restorePurchases(), RestoreResult.noPurchases);
    expect(await IapService.restorePurchases(), RestoreResult.noPurchases);
    expect(await IapService.buyRemoveAds(), IapResult.productNotFound);
    expect(await IapService.buyRemoveAds(), IapResult.productNotFound);

    expect(fake.activeListeners, 1);
    expect(fake.restoreCalls, 2);
  });
}
