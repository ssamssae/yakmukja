import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

/// 이 구매로 광고를 지워도 되는지.
///
/// 안드로이드 restorePurchases 는 과거 구매의 상태를 모두 [PurchaseStatus.restored]
/// 로 덮어쓴다(in_app_purchase_android 0.5.0). 그래서 결제 대기(편의점·계좌 이체 등)
/// 구매도 restored 로 온다. 구글 원래 상태가 purchased 일 때만 돈을 낸 구매로 본다.
/// 대기 결제가 끝나면 구글이 purchased 로 구매 갱신을 다시 보낸다.
/// 나눠요(dutch_pay_calculator) T-261206-111 과 같은 동작이다 (T-261206-139).
bool grantsRemoveAds(PurchaseDetails purchase) {
  if (purchase.status != PurchaseStatus.purchased &&
      purchase.status != PurchaseStatus.restored) {
    return false;
  }
  if (purchase is GooglePlayPurchaseDetails) {
    return purchase.billingClientPurchase.purchaseState ==
        PurchaseStateWrapper.purchased;
  }
  return true;
}
