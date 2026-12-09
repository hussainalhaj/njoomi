import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../core/plan.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../l10n/lang.dart';
import 'parent_shell.dart';

/// Opens the Premium screen. [reason] explains which Premium feature the parent just tried to use.
Future<void> showPremium(BuildContext context, {String? reason}) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => PremiumScreen(reason: reason)));

/// Premium benefits, shared by the Premium screen and the guide.
List<(IconData, String)> premiumBenefits() => [
      (Icons.groups_rounded, tr('أطفال بلا حدود، وولي أمر ثانٍ', 'Unlimited children, plus a second parent')),
      (Icons.add_photo_alternate_outlined, tr('صور خاصة للمكافآت وأهداف الأحلام مثل رحلة الإمارات', 'Your own reward photos and dream goals like the UAE trip')),
      (Icons.bar_chart_rounded, tr('تقارير التقدّم الأسبوعية والشهرية', 'Weekly and monthly progress reports')),
      (Icons.military_tech_outlined, tr('كل الأوسمة', 'All badges')),
      (Icons.nightlight_round, tr('باقات المواسم: تحديات رمضان والعيد', 'Seasonal packs: Ramadan and Eid challenges')),
      (Icons.emoji_emotions_outlined, tr('ثيم علي وملصقاته في تطبيق الأطفال', 'Ali theme and stickers in the kids\' app')),
    ];

class PremiumScreen extends ConsumerStatefulWidget {
  const PremiumScreen({super.key, this.reason});
  final String? reason;
  @override
  ConsumerState<PremiumScreen> createState() => _PremiumScreenState();
}

class _PremiumScreenState extends ConsumerState<PremiumScreen> {
  final billing = Billing.instance;
  Map<String, ProductDetails> plans = {};
  bool loadingProducts = true;
  bool buying = false;
  StreamSubscription<BillingEvent>? sub;

  @override
  void initState() {
    super.initState();
    billing.start();
    sub = billing.events.listen(_onEvent);
    _load();
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final plan = ref.read(planProvider);
    if (plan.data == null) await plan.refresh();
    try {
      final all = await billing.products();
      plans = billing.pickPlans(all, founding: ref.read(planProvider).founding);
    } catch (_) {
      plans = {};
    }
    if (mounted) setState(() => loadingProducts = false);
  }

  Future<void> _onEvent(BillingEvent e) async {
    if (!mounted) return;
    setState(() => buying = false);
    switch (e) {
      case BillingEvent.success:
        await ref.read(planProvider).refresh();
        ref.read(familyProvider).refresh();
        if (mounted) toast(context, tr('شكراً لكم! تم تفعيل بريميوم لعائلتكم ⭐', 'Thank you! Premium is now active for your family ⭐'));
      case BillingEvent.pending:
        toast(context, tr('الدفع قيد المعالجة لدى Google Play. سيتفعّل بريميوم فور اكتماله.',
            'Payment is being processed by Google Play. Premium starts as soon as it completes.'));
      case BillingEvent.canceled:
        break;
      case BillingEvent.error:
        toast(context, tr('لم تكتمل عملية الدفع. حاول مرة أخرى.', 'The payment did not complete. Please try again.'), error: true);
      case BillingEvent.verifyFailed:
        toast(context, tr('تم الدفع لكن تعذّر التحقق الآن. اضغط «استعادة المشتريات» بعد قليل.',
            'Payment went through but could not be verified yet. Tap "Restore purchases" in a moment.'), error: true);
    }
  }

  Future<void> _buy(ProductDetails p) async {
    final fid = ref.read(familyProvider).familyId;
    if (fid.isEmpty) return;
    setState(() => buying = true);
    try {
      await billing.buy(p, fid);
    } catch (_) {
      if (mounted) {
        setState(() => buying = false);
        toast(context, tr('تعذّر فتح Google Play.', 'Could not open Google Play.'), error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = ref.watch(planProvider);
    final theme = Theme.of(context);
    final until = plan.premiumUntil;
    final untilText = until == null ? '' : '${until.day}/${until.month}/${until.year}';

    return Scaffold(
      appBar: AppBar(title: Text(tr('نجومي بريميوم', 'NJOOMI Premium'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
        Center(child: ClipRRect(borderRadius: BorderRadius.circular(24),
            child: Image.asset('assets/welcome/ali_bg.jpg', height: 160))),
        const SizedBox(height: 12),
        Text(tr('نجوم أكثر لكل العائلة', 'More stars for the whole family'),
            textAlign: TextAlign.center, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        if (widget.reason != null) ...[
          const SizedBox(height: 8),
          Text(widget.reason!, textAlign: TextAlign.center, style: TextStyle(color: Brand.warning, fontWeight: FontWeight.w700)),
        ],
        const SizedBox(height: 16),
        _statusCard(plan, untilText),
        const SizedBox(height: 16),
        for (final (icon, text) in premiumBenefits())
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(backgroundColor: Brand.gold.withAlpha(90), child: Icon(icon, color: Brand.emeraldDark)),
            title: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        const SizedBox(height: 4),
        Text(tr('المجاني دائماً: ولي أمر واحد وحتى طفلين، المهام والصلوات والنجوم ومتجر مكافآت أساسي.',
                'Always free: 1 parent and up to 2 children, tasks, prayers, stars and a basic rewards store.'),
            style: theme.textTheme.bodySmall),
        const SizedBox(height: 20),
        if (plan.lifetime)
          const SizedBox.shrink()
        else if (!billing.supported)
          _note(tr('الاشتراك متاح من تطبيق نجومي على أندرويد عبر Google Play.',
              'Subscribe from the NJOOMI Android app through Google Play.'))
        else if (loadingProducts)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if (plans.isEmpty)
          _note(tr('الخطط غير متاحة الآن. تأكد من الاتصال بالإنترنت ومن حسابك في Google Play.',
              'Plans are not available right now. Check your internet connection and your Google Play account.'))
        else ...[
          if (plans[PlayProducts.yearly] != null)
            _planCard(plans[PlayProducts.yearly]!, tr('سنوي', 'Yearly'),
                plan.founding ? tr('خصم العائلات المؤسِّسة', 'Founding families discount') : tr('أفضل قيمة', 'Best value'),
                highlight: true),
          if (plans[PlayProducts.monthly] != null) _planCard(plans[PlayProducts.monthly]!, tr('شهري', 'Monthly'), null),
          if (plans[PlayProducts.lifetime] != null)
            _planCard(plans[PlayProducts.lifetime]!, tr('مدى الحياة', 'Lifetime'), tr('دفعة واحدة', 'Pay once')),
          const SizedBox(height: 8),
          if (plan.onFoundingTrial)
            Text(tr('اشتراكك يبدأ بعد انتهاء فترتك المجانية، ولا تخسر أي يوم منها.',
                    'Your free founding period is kept: paid time is added after it ends.'),
                textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
          TextButton(onPressed: buying ? null : () => billing.restore(), child: Text(tr('استعادة المشتريات', 'Restore purchases'))),
        ],
        const SizedBox(height: 8),
        Text(
          tr('الدفع عبر Google Play: Google Pay أو البطاقة أو رصيد الهاتف. يتجدد الاشتراك تلقائياً ويمكن إلغاؤه في أي وقت من Google Play ← الدفعات والاشتراكات.',
              'Paid through Google Play: Google Pay, card or carrier billing. Subscriptions renew automatically; cancel any time in Google Play > Payments & subscriptions.'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ]),
    );
  }

  Widget _statusCard(PlanData plan, String until) {
    final (IconData icon, Color color, String text) = plan.lifetime
        ? (Icons.workspace_premium, Brand.success, tr('عائلتكم مشتركة في بريميوم مدى الحياة. شكراً لكم!', 'Your family has Premium for life. Thank you!'))
        : plan.onFoundingTrial
            ? (Icons.celebration_outlined, Brand.emerald,
                tr('أنتم من العائلات المؤسِّسة 🎉 بريميوم مجاني حتى $until (${plan.daysLeft ?? 0} يوماً متبقياً).',
                    'You are a founding family 🎉 Premium is free until $until (${plan.daysLeft ?? 0} days left).'))
            : plan.premium
                ? (Icons.verified, Brand.success, tr('بريميوم مفعّل حتى $until.', 'Premium is active until $until.'))
                : (Icons.star_border_rounded, Brand.warning,
                    tr('عائلتكم على الخطة المجانية. كل ما أنشأتموه محفوظ.', 'Your family is on the Free plan. Everything you created is kept.'));
    return Card(
      color: color.withAlpha(20),
      child: ListTile(leading: Icon(icon, color: color, size: 32), title: Text(text, style: const TextStyle(fontWeight: FontWeight.w700))),
    );
  }

  Widget _planCard(ProductDetails p, String title, String? badge, {bool highlight = false}) => Card(
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: highlight ? Brand.goldDeep : Colors.black12, width: highlight ? 2.5 : 1)),
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  if (badge != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: Brand.gold, borderRadius: BorderRadius.circular(10)),
                      child: Text(badge, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Brand.ink)),
                    ),
                  ],
                ]),
                const SizedBox(height: 4),
                Text(p.price, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700), textDirection: TextDirection.ltr),
              ]),
            ),
            FilledButton(
              onPressed: buying ? null : () => _buy(p),
              child: Text(p.id == PlayProducts.lifetime ? tr('شراء', 'Buy') : tr('اشترك', 'Subscribe')),
            ),
          ]),
        ),
      );

  Widget _note(String text) => Card(
        child: Padding(padding: const EdgeInsets.all(16), child: Text(text, textAlign: TextAlign.center)),
      );
}

/// A small banner for the parent dashboard: founding countdown, or an invitation to Premium on the Free plan.
class PlanBanner extends ConsumerWidget {
  const PlanBanner({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(planProvider);
    if (plan.loading || plan.data == null || plan.lifetime) return const SizedBox.shrink();
    final days = plan.daysLeft ?? 0;
    String? text;
    if (plan.onFoundingTrial) {
      text = tr('بريميوم مجاني للعائلات المؤسِّسة: باقي $days يوماً', 'Free Premium for founding families: $days days left');
    } else if (!plan.premium) {
      text = tr('أنتم على الخطة المجانية. اكتشفوا بريميوم ⭐', 'You are on the Free plan. Discover Premium ⭐');
    } else if (days <= 7) {
      text = tr('ينتهي بريميوم بعد $days أيام', 'Premium ends in $days days');
    }
    if (text == null) return const SizedBox.shrink();
    return Card(
      color: Brand.gold.withAlpha(90),
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.asset('assets/welcome/ali_face.png', width: 44, height: 44)),
        title: Text(text, style: const TextStyle(fontWeight: FontWeight.w800)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => showPremium(context),
      ),
    );
  }
}

/// Used by guard(): the server said a Premium feature was used on the Free plan.
void openPremiumFromError(BuildContext context) => showPremium(context,
    reason: tr('هذه الميزة ضمن بريميوم.', 'This feature is part of Premium.'));
