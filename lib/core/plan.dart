import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import '../l10n/lang.dart';
import 'api.dart';
import 'format.dart';

/// Google Play product ids. Create them in Play Console > Monetize (see docs/MONETIZATION.md).
class PlayProducts {
  static const monthly = 'njoomi_premium_monthly';
  static const yearly = 'njoomi_premium_yearly';
  static const lifetime = 'njoomi_premium_lifetime';
  static const subscriptions = {monthly, yearly};
  static const all = {monthly, yearly, lifetime};

  /// Offer tag on the yearly plan's discounted "founding families" offer.
  static const foundingOfferTag = 'founding';
}

/// The family's plan, as the server sees it (get_plan). The app never decides Premium on its own.
class PlanData extends ChangeNotifier {
  Map<String, dynamic>? data;
  bool loading = true;

  bool get premium => data?['premium'] == true;
  bool get founding => data?['founding'] == true;
  bool get lifetime => data?['lifetime'] == true;
  String? get source => data?['source'] as String?;
  int? get daysLeft => data?['days_left'] == null ? null : asInt(data?['days_left']);
  DateTime? get premiumUntil => DateTime.tryParse('${data?['premium_until'] ?? ''}')?.toLocal();
  int get children => asInt(data?['children']);
  int get freeChildren => data == null ? 2 : asInt(data?['free_children']);
  bool get onFoundingTrial => premium && source == 'founding' && !lifetime;

  Future<void> refresh() async {
    try {
      data = Map<String, dynamic>.from(await Api.instance.rpc('get_plan'));
    } catch (_) {
      // keep the last known plan; the server enforces limits anyway
    }
    loading = false;
    notifyListeners();
  }
}

final planProvider = ChangeNotifierProvider<PlanData>((ref) => PlanData()..refresh());

/// Google Play Billing. Every purchase is sent to the verify-purchase edge function, which checks it with
/// Google and updates the family's plan; only then is the purchase completed (acknowledged) on the phone.
class Billing {
  Billing._();
  static final Billing instance = Billing._();

  // Touched only on Android, so the web app (iPads) never initialises the billing plugin.
  InAppPurchase get _iap => InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _sub;
  final _events = StreamController<BillingEvent>.broadcast();
  Stream<BillingEvent> get events => _events.stream;

  /// Purchases run only in the Android app (Google Play). The web app on iPads shows the plan only.
  bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void start() {
    if (!supported || _sub != null) return;
    _sub = _iap.purchaseStream.listen(_onPurchases, onError: (_) => _events.add(BillingEvent.error));
  }

  Future<List<ProductDetails>> products() async {
    if (!supported || !await _iap.isAvailable()) return [];
    final r = await _iap.queryProductDetails(PlayProducts.all);
    return r.productDetails;
  }

  /// One entry per plan: the founding discount offer on yearly when [founding], otherwise the base plan.
  Map<String, ProductDetails> pickPlans(List<ProductDetails> all, {required bool founding}) {
    final out = <String, ProductDetails>{};
    for (final p in all) {
      final tags = _offerTags(p);
      final isFoundingOffer = tags.contains(PlayProducts.foundingOfferTag);
      if (p.id == PlayProducts.yearly) {
        if (founding && isFoundingOffer) {
          out[p.id] = p;
        } else if (!isFoundingOffer && (!founding || !out.containsKey(p.id))) {
          out.putIfAbsent(p.id, () => p);
        }
      } else if (!isFoundingOffer) {
        out.putIfAbsent(p.id, () => p);
      }
    }
    return out;
  }

  List<String> _offerTags(ProductDetails p) {
    if (p is! GooglePlayProductDetails) return const [];
    final i = p.subscriptionIndex;
    final offers = p.productDetails.subscriptionOfferDetails;
    if (i == null || offers == null || i >= offers.length) return const [];
    return offers[i].offerTags;
  }

  Future<void> buy(ProductDetails p, String familyId) async {
    // The family id travels to Google as the obfuscated account id, so a purchase is tied to one family.
    // On Google Play, subscriptions and the lifetime product are both bought with buyNonConsumable.
    await _iap.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: p, applicationUserName: familyId));
  }

  Future<void> restore() => _iap.restorePurchases();

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    for (final p in list) {
      switch (p.status) {
        case PurchaseStatus.pending:
          _events.add(BillingEvent.pending);
        case PurchaseStatus.canceled:
          _events.add(BillingEvent.canceled);
          if (p.pendingCompletePurchase) await _iap.completePurchase(p);
        case PurchaseStatus.error:
          _events.add(BillingEvent.error);
          if (p.pendingCompletePurchase) await _iap.completePurchase(p);
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          final ok = await _verify(p);
          if (ok && p.pendingCompletePurchase) await _iap.completePurchase(p);
          _events.add(ok ? BillingEvent.success : BillingEvent.verifyFailed);
      }
    }
  }

  Future<bool> _verify(PurchaseDetails p) async {
    try {
      final r = await Api.instance.client.functions.invoke('verify-purchase', body: {
        'productId': p.productID,
        'purchaseToken': p.verificationData.serverVerificationData,
      });
      return (r.data as Map?)?['ok'] == true;
    } catch (_) {
      return false;
    }
  }
}

enum BillingEvent { success, pending, canceled, error, verifyFailed }

/// Short plan label for settings and banners.
String planLabel(PlanData p) {
  if (p.lifetime) return tr('بريميوم مدى الحياة', 'Premium for life');
  if (p.onFoundingTrial) return tr('بريميوم مجاني للعائلات المؤسِّسة', 'Free Premium for founding families');
  if (p.premium) return tr('بريميوم', 'Premium');
  return tr('المجاني', 'Free');
}
