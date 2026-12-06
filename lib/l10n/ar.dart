// Arabic UI strings for NJOOMI. All user-facing text lives here.
// Decision: Arabic is the only UI language in v1, so a plain constants file
// is simpler and safer than ARB code generation. Keys stay stable for a future
// English file.

class Ar {
  Ar._();

  static const appName = 'نجومي';
  static const appNameEn = 'NJOOMI';
  static const slogan = 'كل إنجاز يستاهل نجمة';

  // auth
  static const createAccount = 'إنشاء حساب جديد';
  static const login = 'تسجيل الدخول';
  static const familyName = 'اسم العائلة';
  static const email = 'البريد الإلكتروني';
  static const password = 'كلمة المرور';
  static const forgotPassword = 'نسيت كلمة المرور؟';
  static const addChild = 'إضافة طفل';
  static const familySetup = 'إعداد حساب العائلة';
  static const iAmParent = 'أنا ولي الأمر';
  static const iAmChild = 'جهاز طفل';
  static const pairDevice = 'ربط جهاز الطفل';
  static const pairingCode = 'رمز الربط';
  static const pairingHint = 'اطلب من ولي الأمر رمز الربط من: الأبناء ← الأجهزة';
  static const whoIsUsing = 'من يستخدم التطبيق الآن؟';
  static const parentMode = 'وضع ولي الأمر';
  static const enterPin = 'أدخل الرمز السري';
  static const wrongPin = 'الرمز السري غير صحيح';
  static const checkEmail = 'أرسلنا رسالة تأكيد إلى بريدك الإلكتروني. افتح الرسالة من هذا الهاتف واضغط رابط التأكيد ليفتح نجومي مباشرة. إذا فتحت الرابط من جهاز آخر فسيتم تأكيد حسابك أيضاً، ثم عد إلى التطبيق وسجّل الدخول.';
  static const resetSent = 'إذا كان البريد مسجلاً، فستصلك رسالة لإعادة تعيين كلمة المرور.';
  static const logout = 'تسجيل الخروج';
  static const yourName = 'اسمك (اختياري)';
  static const country = 'الدولة';
  static const timeZone = 'المنطقة الزمنية';
  static const joinAsGuardian = 'لدي رمز دعوة من ولي أمر';
  static const inviteCode = 'رمز الدعوة';

  // common
  static const save = 'حفظ';
  static const cancel = 'إلغاء';
  static const confirm = 'تأكيد';
  static const next = 'التالي';
  static const back = 'رجوع';
  static const done = 'تم';
  static const edit = 'تعديل';
  static const archive = 'أرشفة';
  static const delete = 'حذف';
  static const retry = 'إعادة المحاولة';
  static const loading = 'جارٍ التحميل…';
  static const required = 'هذا الحقل مطلوب';
  static const optional = 'اختياري';
  static const star = 'نجمة';
  static const stars = 'نجمة';
  static const today = 'اليوم';
  static const yesterday = 'أمس';
  static const offlineCached = 'غير متصل – آخر رصيد مؤكد';
  static const waitingConnection = 'بانتظار الاتصال بالإنترنت';
  static const nothingHere = 'لا يوجد شيء هنا بعد';
  static const reason = 'السبب';
  static const notes = 'ملاحظات';

  // child nav
  static const navHome = 'الرئيسية';
  static const navTasks = 'مهامي';
  static const navRewards = 'المكافآت';
  static const navAchievements = 'إنجازاتي';
  static const navAccount = 'حسابي';

  // parent nav
  static const navDashboard = 'لوحة التحكم';
  static const navChildren = 'الأبناء';
  static const navActivities = 'الأنشطة';
  static const navApprovals = 'الموافقات';
  static const navParentRewards = 'المكافآت';
  static const navReports = 'التقارير';
  static const navSettings = 'الإعدادات';

  // child home
  static String hello(String name) => 'أهلاً يا $name!';
  static const yourStars = 'رصيد نجومك';
  static const lifetimeStars = 'مجموع النجوم المكتسبة';
  static const starsToday = 'نجوم اليوم';
  static const completedToday = 'أُنجز اليوم';
  static const awaitingApproval = 'بانتظار الموافقة';
  static const remaining = 'متبقية';
  static const myGoal = 'هدفي';
  static String goalLeft(int n) => 'باقي $n نجمة لتحقيق هدفك!';
  static const goalReached = 'رصيدك يكفي لتحقيق هدفك!';
  static const chooseGoal = 'اختر هدفاً للادخار';
  static const prayerTracker = 'صلواتي اليوم';
  static String streak(int n) => '$n يوم متتالٍ';

  // activity statuses
  static const stAvailable = 'متاحة للإنجاز';
  static const stPending = 'بانتظار الموافقة';
  static const stDone = 'تم الإنجاز';
  static const stReview = 'يحتاج إلى مراجعة';
  static const stExcused = 'معذور';
  static const stNotRequired = 'غير مطلوب اليوم';
  static const stIncomplete = 'غير مكتملة';
  static const markDone = 'تم الإنجاز';
  static const sentForApproval = 'أُرسل الطلب إلى ولي الأمر';
  static String earned(int n) => 'أحسنت! حصلت على $n نجمة';
  static const atMosque = 'صليتها في المسجد؟';
  static const whichPrayer = 'أي صلاة؟';

  // timers / details
  static const startTimer = 'ابدأ المؤقت';
  static const pause = 'إيقاف مؤقت';
  static const resume = 'استئناف';
  static const finish = 'إنهاء';
  static const minutes = 'دقيقة';
  static const bookName = 'اسم الكتاب';
  static const pageCount = 'عدد الصفحات';
  static const readingTime = 'مدة القراءة (دقائق)';
  static const quantity = 'الكمية';

  // rewards
  static const rewardStore = 'متجر المكافآت';
  static const redeem = 'استبدال النجوم';
  static String needMore(int n) => 'تحتاج $n نجمة إضافية';
  static String confirmRedeem(String name, int cost) => 'هل تريد استبدال $cost نجمة بمكافأة «$name»؟';
  static const redeemSent = 'أُرسل طلبك. نجومك محجوزة حتى يوافق ولي الأمر.';
  static const myRedemptions = 'طلبات المكافآت';
  static const pointsHistory = 'سجل النجوم';
  static const outOfStock = 'نفدت الكمية';
  static const setAsGoal = 'اجعلها هدفي';
  static const removeGoal = 'إلغاء الهدف';
  static const cancelRequest = 'إلغاء الطلب';

  // redemption statuses
  static const rdPending = 'بانتظار الموافقة';
  static const rdApproved = 'بانتظار تسليم المكافأة';
  static const rdDelivered = 'تم استلام المكافأة';
  static const rdRejected = 'تم الرفض';
  static const rdCancelled = 'تم الإلغاء';
  static const rdRefunded = 'تم استرجاع النجوم';

  // parent
  static const pendingApprovals = 'موافقات معلقة';
  static const pendingRewards = 'طلبات مكافآت';
  static const awaitingDelivery = 'بانتظار التسليم';
  static const pointsToday = 'نجوم اليوم';
  static const activeChildren = 'الأبناء';
  static const recentActivity = 'آخر الحركات';
  static const quickRecord = 'تسجيل سريع';
  static const viewProfile = 'الملف';
  static const approve = 'موافقة';
  static const approveAll = 'موافقة على المحدد';
  static const returnForReview = 'إعادة للمراجعة';
  static const reject = 'رفض';
  static const confirmDelivery = 'تأكيد التسليم';
  static const refund = 'استرجاع النجوم';
  static const manualPoints = 'نجوم يدوية / تصحيح';
  static const addStars = 'إضافة نجوم';
  static const deductStars = 'تصحيح (خصم)';
  static const reverse = 'عكس الحركة';
  static const behaviorEval = 'تقييم السلوك';
  static const devices = 'الأجهزة';
  static const newPairingCode = 'إنشاء رمز ربط';
  static String codeValid(String time) => 'الرمز صالح لمرة واحدة حتى $time';
  static const revoke = 'إلغاء الوصول';
  static const childPin = 'الرمز السري للطفل';
  static const removePin = 'إزالة الرمز';
  static const interfaceMode = 'واجهة الطفل';
  static const modeEarly = 'الطفولة المبكرة';
  static const modeStandard = 'طفل';
  static const modeTeen = 'يافع';
  static const changePhoto = 'تغيير الصورة';
  static const chooseAvatar = 'اختر شخصية';
  static const nickname = 'اسم التدليل';
  static const age = 'العمر';
  static const name = 'الاسم';
  static const color = 'اللون المفضل';
  static const assignTo = 'يظهر لـ';
  static const pointsFor = 'النجوم لكل طفل';
  static const defaultPoints = 'النجوم الافتراضية';
  static const category = 'الفئة';
  static const activityType = 'نوع النشاط';
  static const maxPerPeriod = 'الحد الأقصى';
  static const perDay = 'في اليوم';
  static const perWeek = 'في الأسبوع';
  static const perMonth = 'في الشهر';
  static const parentAssisted = 'بمساعدة ولي الأمر';
  static const frequencyLabel = 'وصف التكرار (اختياري)';
  static const specialMoments = 'إنجازات خاصة';
  static const specialMomentsHint = 'سجّلها عندما تحدث، مثل اختبار أو حفظ سورة';
  static const dreamRewards = 'مكافآت الأحلام';
  static const dreamHint = 'ادّخر نجومك يوماً بعد يوم للوصول إلى حلمك';
  static const allCategories = 'الكل';
  static const rewardCategory = 'الفئة';
  static const pricingMode = 'طريقة التسعير';
  static const pricingCash = 'نقدي';
  static const pricingItem = 'هدية أو نشاط';
  static const pricingFixed = 'سعر ثابت';
  static const valueQar = 'القيمة بالريال';
  static const savingsGoal = 'مكافأة حلم (هدف ادخار)';
  static const pricingRule = 'النقدي: كل ١ ريال = ٥٠ نجمة • الهدايا والأنشطة: كل ١ ريال = ٣٠ نجمة';
  static const total = 'إجمالاً';
  static const needsApproval = 'يتطلب موافقة ولي الأمر';
  static const schoolDaysOnly = 'أيام الدراسة فقط';
  static const active = 'مفعّل';
  static const pauseForChild = 'إيقاف مؤقت';
  static const excuse = 'معذور اليوم';
  static const newActivity = 'نشاط جديد';
  static const newReward = 'مكافأة جديدة';
  static const cost = 'عدد النجوم المطلوبة';
  static const inventory = 'الكمية المتاحة (اختياري)';
  static const maxPerChild = 'حد لكل طفل (اختياري)';
  static const allChildren = 'كل الأبناء';
  static const exportCsv = 'تصدير CSV';
  static const exportData = 'تصدير بيانات العائلة';
  static const deleteFamily = 'حذف حساب العائلة نهائياً';
  static const guardians = 'أولياء الأمور';
  static const inviteGuardian = 'دعوة ولي أمر آخر';
  static const fivePrayerBonus = 'مكافأة إتمام الصلوات الخمس';
  static const correctionWindow = 'أيام تسجيل الأنشطة الفائتة';
  static const mosqueMax = 'أقصى مكافآت المسجد يومياً';
  static const achievementsOn = 'الإنجازات والأوسمة';
  static const holidays = 'الإجازات';
  static const schoolDays = 'أيام الدراسة';
  static const notificationsTitle = 'الإشعارات';
  static const privacy = 'الخصوصية والبيانات';
  static const theme = 'المظهر';
  static const darkMode = 'الوضع الليلي';
  static const reduceMotion = 'تقليل الحركة';
  static const basicNeedsNote =
      'الاحتياجات الأساسية كالطعام والتعليم والرعاية الصحية والنوم والمحبة لا ترتبط بالنجوم أبداً. قدّم فقط المكافآت التي تستطيع الوفاء بها.';
  static const pointsNoValue = 'النجوم وحدات تشجيعية داخل العائلة، لا تُشترى ولا تُباع. عند اختيار مكافأة نقدية يقدّمها ولي الأمر بنفسه للطفل خارج التطبيق.';

  static const weekdays = ['الأحد', 'الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];

  static const ratings = {
    'excellent': 'ممتاز',
    'very_good': 'جيد جداً',
    'good': 'جيد',
    'needs_improvement': 'يحتاج إلى تحسين',
  };

  static const behaviorCategories = [
    'احترام الآخرين', 'الصدق والأمانة', 'التعاون', 'تحمل المسؤولية', 'التحكم في الغضب', 'مساعدة الآخرين',
  ];

  static const kinds = {
    'once_daily': 'مرة في اليوم',
    'multi_daily': 'عدة مرات في اليوم',
    'weekly': 'أسبوعي',
    'monthly': 'شهري',
    'occasional': 'عند حدوثه (لكل مرة)',
    'weekdays': 'أيام محددة',
    'one_time': 'مرة واحدة',
    'duration': 'حسب المدة',
    'quantity': 'حسب الكمية',
    'evaluated': 'تقييم ولي الأمر',
    'bonus': 'مكافأة إضافية مشروطة',
  };

  static const txTypes = {
    'activity_credit': 'إنجاز نشاط',
    'daily_bonus': 'مكافأة يومية',
    'achievement_bonus': 'مكافأة إنجاز',
    'manual_bonus': 'مكافأة من ولي الأمر',
    'redemption_debit': 'استبدال مكافأة',
    'redemption_refund': 'استرجاع نجوم',
    'correction': 'تصحيح',
  };

  // Server error codes -> Arabic.
  static const errors = {
    'FORBIDDEN': 'ليست لديك صلاحية لهذا الإجراء.',
    'NOT_FOUND': 'العنصر غير موجود.',
    'INSUFFICIENT_POINTS': 'الرصيد المتاح لا يكفي.',
    'LIMIT_REACHED': 'تم الوصول إلى الحد المسموح.',
    'DUPLICATE': 'تم تسجيل هذا من قبل.',
    'EXCUSED': 'هذا النشاط معذور اليوم.',
    'NOT_SCHEDULED': 'هذا النشاط غير مجدول لهذا اليوم.',
    'FUTURE_DATE': 'لا يمكن التسجيل لتاريخ لاحق.',
    'DATE_OUT_OF_RANGE': 'التاريخ خارج الفترة المسموح بها.',
    'PARENT_ONLY': 'يقيّم ولي الأمر هذا النشاط.',
    'PRAYER_REQUIRED': 'اختر الصلاة أولاً.',
    'OUT_OF_STOCK': 'نفدت كمية هذه المكافأة.',
    'NOT_AVAILABLE': 'هذه المكافأة غير متاحة حالياً.',
    'INVALID_STATE': 'تغيرت حالة الطلب. حدّث الصفحة.',
    'INVALID_CODE': 'الرمز غير صحيح أو منتهي الصلاحية.',
    'RATE_LIMITED': 'محاولات كثيرة. حاول بعد 15 دقيقة.',
    'INVALID_PIN': 'الرمز السري من 4 إلى 6 أرقام.',
    'REASON_REQUIRED': 'اكتب السبب.',
    'NOT_REVERSIBLE': 'لا يمكن عكس هذه الحركة.',
    'ALREADY_REVERSED': 'تم عكس هذه الحركة من قبل.',
    'ALREADY_MEMBER': 'هذا الحساب مرتبط بعائلة بالفعل.',
    'PARENT_ACCOUNT': 'هذا حساب ولي أمر. استخدم جهاز الطفل.',
    'OTHER_FAMILY': 'هذا الجهاز مرتبط بعائلة أخرى.',
    'INVALID_TIME_ZONE': 'المنطقة الزمنية غير صحيحة.',
    'INVALID_INPUT': 'تحقق من البيانات المدخلة.',
    'CONFIRMATION_MISMATCH': 'اسم العائلة غير مطابق.',
    'IDEMPOTENCY_CONFLICT': 'تعارض في الطلب. حاول مرة أخرى.',
    'LEDGER_IMMUTABLE': 'لا يمكن تعديل سجل النجوم.',
    'network': 'تعذر الاتصال بالإنترنت. حاول مرة أخرى.',
    'invalid_credentials': 'البريد الإلكتروني أو كلمة المرور غير صحيحة.',
    'email_not_confirmed': 'لم يتم تأكيد البريد الإلكتروني بعد.',
    'user_already_exists': 'هذا البريد مسجل بالفعل.',
    'weak_password': 'كلمة المرور ضعيفة. استخدم 8 أحرف على الأقل وتتضمن رقماً واحداً على الأقل.',
    'session_expired': 'انتهت الجلسة. سجّل الدخول من جديد.',
    'unknown': 'حدث خطأ غير متوقع. حاول مرة أخرى.',
  };
}
