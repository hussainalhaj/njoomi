import 'lang.dart';

// Arabic UI strings for NJOOMI. All user-facing text lives here.
// Decision: Arabic is the only UI language in v1, so a plain constants file
// is simpler and safer than ARB code generation. Keys stay stable for a future
// English file.

class Ar {
  Ar._();

  static String get appName => tr('نجومي', 'NJOOMI');
  static const appNameEn = 'NJOOMI';
  static String get slogan => tr('كل إنجاز يستاهل نجمة', 'Every achievement deserves a star');

  // auth
  static String get createAccount => tr('إنشاء حساب جديد', 'Create a new account');
  static String get login => tr('تسجيل الدخول', 'Sign in');
  static String get familyName => tr('اسم العائلة', 'Family name');
  static String get email => tr('البريد الإلكتروني', 'Email');
  static String get password => tr('كلمة المرور', 'Password');
  static String get forgotPassword => tr('نسيت كلمة المرور؟', 'Forgot password?');
  static String get addChild => tr('إضافة طفل', 'Add child');
  static String get familySetup => tr('إعداد حساب العائلة', 'Set up the family account');
  static String get iAmParent => tr('أنا ولي الأمر', 'I am a parent');
  static String get iAmChild => tr('جهاز طفل', 'Child device');
  static String get pairDevice => tr('ربط جهاز الطفل', 'Link the child\'s device');
  static String get pairingCode => tr('رمز الربط', 'Link code');
  static String get pairingHint => tr('اطلب من ولي الأمر رمز الربط من: الأبناء ← الأجهزة', 'Ask your parent for the link code from: Children → Devices');
  static String get whoIsUsing => tr('من يستخدم التطبيق الآن؟', 'Who is using the app now?');
  static String get parentMode => tr('وضع ولي الأمر', 'Parent mode');
  static String get enterPin => tr('أدخل الرمز السري', 'Enter the PIN');
  static String get wrongPin => tr('الرمز السري غير صحيح', 'Wrong PIN');
  static String get checkEmail => tr('أرسلنا رسالة تأكيد إلى بريدك الإلكتروني. افتح الرسالة من هذا الهاتف واضغط رابط التأكيد ليفتح نجومي مباشرة. إذا فتحت الرابط من جهاز آخر فسيتم تأكيد حسابك أيضاً، ثم عد إلى التطبيق وسجّل الدخول.', 'We sent a confirmation email. Open it on this phone and tap the confirmation link to open NJOOMI directly. If you open the link on another device your account is confirmed too; then come back to the app and sign in.');
  static String get resetSent => tr('إذا كان البريد مسجلاً، فستصلك رسالة لإعادة تعيين كلمة المرور.', 'If the email is registered, you will receive a message to reset your password.');
  static String get logout => tr('تسجيل الخروج', 'Sign out');
  static String get yourName => tr('اسمك (اختياري)', 'Your name (optional)');
  static String get country => tr('الدولة', 'Country');
  static String get timeZone => tr('المنطقة الزمنية', 'Time zone');
  static String get joinAsGuardian => tr('لدي رمز دعوة من ولي أمر', 'I have an invitation code from a parent');
  static String get inviteCode => tr('رمز الدعوة', 'Invitation code');

  // common
  static String get save => tr('حفظ', 'Save');
  static String get cancel => tr('إلغاء', 'Cancel');
  static String get confirm => tr('تأكيد', 'Confirm');
  static String get next => tr('التالي', 'Next');
  static String get back => tr('رجوع', 'Back');
  static String get done => tr('تم', 'Done');
  static String get edit => tr('تعديل', 'Edit');
  static String get archive => tr('أرشفة', 'Archive');
  static String get delete => tr('حذف', 'Delete');
  static String get retry => tr('إعادة المحاولة', 'Try again');
  static String get loading => tr('جارٍ التحميل…', 'Loading…');
  static String get required => tr('هذا الحقل مطلوب', 'This field is required');
  static String get optional => tr('اختياري', 'optional');
  static String get star => tr('نجمة', 'star');
  static String get stars => tr('نجمة', 'star');
  static String get today => tr('اليوم', 'Today');
  static String get yesterday => tr('أمس', 'Yesterday');
  static String get offlineCached => tr('غير متصل – آخر رصيد مؤكد', 'Offline – last confirmed balance');
  static String get waitingConnection => tr('بانتظار الاتصال بالإنترنت', 'Waiting for an internet connection');
  static String get nothingHere => tr('لا يوجد شيء هنا بعد', 'Nothing here yet');
  static String get reason => tr('السبب', 'Reason');
  static String get notes => tr('ملاحظات', 'Notes');

  // child nav
  static String get navHome => tr('الرئيسية', 'Home');
  static String get navTasks => tr('مهامي', 'My tasks');
  static String get navRewards => tr('المكافآت', 'Rewards');
  static String get navAchievements => tr('إنجازاتي', 'My achievements');
  static String get navAccount => tr('حسابي', 'My account');

  // parent nav
  static String get navDashboard => tr('لوحة التحكم', 'Dashboard');
  static String get navChildren => tr('الأبناء', 'Children');
  static String get navActivities => tr('الأنشطة', 'Activities');
  static String get navApprovals => tr('الموافقات', 'Approvals');
  static String get navParentRewards => tr('المكافآت', 'Rewards');
  static String get navReports => tr('التقارير', 'Reports');
  static String get navSettings => tr('الإعدادات', 'Settings');

  // child home
  static String hello(String name) => tr('أهلاً يا $name!', 'Hello, $name!');
  static String get yourStars => tr('رصيد نجومك', 'Your star balance');
  static String get lifetimeStars => tr('مجموع النجوم المكتسبة', 'Total stars earned');
  static String get starsToday => tr('نجوم اليوم', 'Stars today');
  static String get completedToday => tr('أُنجز اليوم', 'Done today');
  static String get awaitingApproval => tr('بانتظار الموافقة', 'Waiting for approval');
  static String get remaining => tr('متبقية', 'Remaining');
  static String get myGoal => tr('هدفي', 'My goal');
  static String goalLeft(int n) => tr('باقي $n نجمة لتحقيق هدفك!', '$n more stars to reach your goal!');
  static String get goalReached => tr('رصيدك يكفي لتحقيق هدفك!', 'You have enough stars for your goal!');
  static String get chooseGoal => tr('اختر هدفاً للادخار', 'Choose a savings goal');
  static String get prayerTracker => tr('صلواتي اليوم', 'My prayers today');
  static String streak(int n) => tr('$n يوم متتالٍ', '$n days in a row');

  // activity statuses
  static String get stAvailable => tr('متاحة للإنجاز', 'Available');
  static String get stPending => tr('بانتظار الموافقة', 'Waiting for approval');
  static String get stDone => tr('تم الإنجاز', 'Done');
  static String get stReview => tr('يحتاج إلى مراجعة', 'Needs review');
  static String get stExcused => tr('معذور', 'Excused');
  static String get stNotRequired => tr('غير مطلوب اليوم', 'Not required today');
  static String get stIncomplete => tr('غير مكتملة', 'Not completed');
  static String get markDone => tr('تم الإنجاز', 'Done');
  static String get sentForApproval => tr('أُرسل الطلب إلى ولي الأمر', 'Request sent to your parent');
  static String earned(int n) => tr('أحسنت! حصلت على $n نجمة', 'Well done! You earned $n stars');
  static String get atMosque => tr('صليتها في المسجد؟', 'Did you pray it at the mosque?');
  static String get whichPrayer => tr('أي صلاة؟', 'Which prayer?');

  // timers / details
  static String get startTimer => tr('ابدأ المؤقت', 'Start timer');
  static String get pause => tr('إيقاف مؤقت', 'Pause');
  static String get resume => tr('استئناف', 'Resume');
  static String get finish => tr('إنهاء', 'Finish');
  static String get minutes => tr('دقيقة', 'minutes');
  static String get bookName => tr('اسم الكتاب', 'Book title');
  static String get pageCount => tr('عدد الصفحات', 'Number of pages');
  static String get readingTime => tr('مدة القراءة (دقائق)', 'Reading time (minutes)');
  static String get quantity => tr('الكمية', 'Quantity');

  // rewards
  static String get rewardStore => tr('متجر المكافآت', 'Rewards store');
  static String get redeem => tr('استبدال النجوم', 'Redeem stars');
  static String needMore(int n) => tr('تحتاج $n نجمة إضافية', 'You need $n more stars');
  static String confirmRedeem(String name, int cost) => tr('هل تريد استبدال $cost نجمة بمكافأة «$name»؟', 'Do you want to redeem $cost stars for «$name»?');
  static String get redeemSent => tr('أُرسل طلبك. نجومك محجوزة حتى يوافق ولي الأمر.', 'Request sent. Your stars are held until your parent approves.');
  static String get myRedemptions => tr('طلبات المكافآت', 'Reward requests');
  static String get pointsHistory => tr('سجل النجوم', 'Star history');
  static String get outOfStock => tr('نفدت الكمية', 'Out of stock');
  static String get setAsGoal => tr('اجعلها هدفي', 'Make it my goal');
  static String get removeGoal => tr('إلغاء الهدف', 'Remove goal');
  static String get cancelRequest => tr('إلغاء الطلب', 'Cancel request');

  // redemption statuses
  static String get rdPending => tr('بانتظار الموافقة', 'Waiting for approval');
  static String get rdApproved => tr('بانتظار تسليم المكافأة', 'Waiting for the reward to be delivered');
  static String get rdDelivered => tr('تم استلام المكافأة', 'Reward received');
  static String get rdRejected => tr('تم الرفض', 'Declined');
  static String get rdCancelled => tr('تم الإلغاء', 'Cancelled');
  static String get rdRefunded => tr('تم استرجاع النجوم', 'Stars returned');

  // parent
  static String get pendingApprovals => tr('موافقات معلقة', 'Pending approvals');
  static String get pendingRewards => tr('طلبات مكافآت', 'Reward requests');
  static String get awaitingDelivery => tr('بانتظار التسليم', 'Waiting for delivery');
  static String get pointsToday => tr('نجوم اليوم', 'Stars today');
  static String get activeChildren => tr('الأبناء', 'Children');
  static String get recentActivity => tr('آخر الحركات', 'Latest activity');
  static String get quickRecord => tr('تسجيل سريع', 'Quick record');
  static String get viewProfile => tr('الملف', 'Profile');
  static String get approve => tr('موافقة', 'Approve');
  static String get approveAll => tr('موافقة على المحدد', 'Approve selected');
  static String get returnForReview => tr('إعادة للمراجعة', 'Send back for review');
  static String get reject => tr('رفض', 'Decline');
  static String get confirmDelivery => tr('تأكيد التسليم', 'Confirm delivery');
  static String get refund => tr('استرجاع النجوم', 'Return stars');
  static String get manualPoints => tr('نجوم يدوية / تصحيح', 'Manual stars / correction');
  static String get addStars => tr('إضافة نجوم', 'Add stars');
  static String get deductStars => tr('تصحيح (خصم)', 'Correction (deduct)');
  static String get reverse => tr('عكس الحركة', 'Reverse transaction');
  static String get behaviorEval => tr('تقييم السلوك', 'Behaviour rating');
  static String get devices => tr('الأجهزة', 'Devices');
  static String get newPairingCode => tr('إنشاء رمز ربط', 'Create a link code');
  static String codeValid(String time) => tr('الرمز صالح لمرة واحدة حتى $time', 'The code can be used once until $time');
  static String get revoke => tr('إلغاء الوصول', 'Remove access');
  static String get childPin => tr('الرمز السري للطفل', 'Child PIN');
  static String get removePin => tr('إزالة الرمز', 'Remove PIN');
  static String get interfaceMode => tr('واجهة الطفل', 'Child interface');
  static String get modeEarly => tr('الطفولة المبكرة', 'Early childhood');
  static String get modeStandard => tr('طفل', 'Child');
  static String get modeTeen => tr('يافع', 'Teen');
  static String get changePhoto => tr('تغيير الصورة', 'Change photo');
  static String get chooseAvatar => tr('اختر شخصية', 'Choose a character');
  static String get nickname => tr('اسم التدليل', 'Nickname');
  static String get age => tr('العمر', 'Age');
  static String get name => tr('الاسم', 'Name');
  static String get color => tr('اللون المفضل', 'Favourite colour');
  static String get assignTo => tr('يظهر لـ', 'Shown to');
  static String get pointsFor => tr('النجوم لكل طفل', 'Stars per child');
  static String get defaultPoints => tr('النجوم الافتراضية', 'Default stars');
  static String get category => tr('الفئة', 'Category');
  static String get activityType => tr('نوع النشاط', 'Activity type');
  static String get maxPerPeriod => tr('الحد الأقصى', 'Maximum');
  static String get perDay => tr('في اليوم', 'per day');
  static String get perWeek => tr('في الأسبوع', 'per week');
  static String get perMonth => tr('في الشهر', 'per month');
  static String get parentAssisted => tr('بمساعدة ولي الأمر', 'With a parent\'s help');
  static String get frequencyLabel => tr('وصف التكرار (اختياري)', 'Frequency description (optional)');
  static String get specialMoments => tr('إنجازات خاصة', 'Special achievements');
  static String get specialMomentsHint => tr('سجّلها عندما تحدث، مثل اختبار أو حفظ سورة', 'Record them when they happen, like a test or learning a surah');
  static String get dreamRewards => tr('مكافآت الأحلام', 'Dream rewards');
  static String get dreamHint => tr('ادّخر نجومك يوماً بعد يوم للوصول إلى حلمك', 'Save your stars day after day to reach your dream');
  static String get allCategories => tr('الكل', 'All');
  static String get rewardCategory => tr('الفئة', 'Category');
  static String get pricingMode => tr('طريقة التسعير', 'Pricing');
  static String get pricingCash => tr('نقدي', 'Cash');
  static String get pricingItem => tr('هدية أو نشاط', 'Gift or outing');
  static String get pricingFixed => tr('سعر ثابت', 'Fixed price');
  static String get valueQar => tr('القيمة بالريال', 'Value in QAR');
  static String get savingsGoal => tr('مكافأة حلم (هدف ادخار)', 'Dream reward (savings goal)');
  static String get pricingRule => tr('النقدي: كل ١ ريال = ٥٠ نجمة • الهدايا والأنشطة: كل ١ ريال = ٣٠ نجمة', 'Cash: 1 QAR = 50 stars • Gifts and outings: 1 QAR = 30 stars');
  static String get total => tr('إجمالاً', 'In total');
  static String get needsApproval => tr('يتطلب موافقة ولي الأمر', 'Needs parent approval');
  static String get schoolDaysOnly => tr('أيام الدراسة فقط', 'School days only');
  static String get active => tr('مفعّل', 'Active');
  static String get pauseForChild => tr('إيقاف مؤقت', 'Pause');
  static String get excuse => tr('معذور اليوم', 'Excused today');
  static String get newActivity => tr('نشاط جديد', 'New activity');
  static String get newReward => tr('مكافأة جديدة', 'New reward');
  static String get cost => tr('عدد النجوم المطلوبة', 'Stars needed');
  static String get inventory => tr('الكمية المتاحة (اختياري)', 'Available quantity (optional)');
  static String get maxPerChild => tr('حد لكل طفل (اختياري)', 'Limit per child (optional)');
  static String get allChildren => tr('كل الأبناء', 'All children');
  static String get exportCsv => tr('تصدير CSV', 'Export CSV');
  static String get exportData => tr('تصدير بيانات العائلة', 'Export family data');
  static String get deleteFamily => tr('حذف حساب العائلة نهائياً', 'Delete the family account permanently');
  static String get guardians => tr('أولياء الأمور', 'Parents');
  static String get inviteGuardian => tr('دعوة ولي أمر آخر', 'Invite another parent');
  static String get fivePrayerBonus => tr('مكافأة إتمام الصلوات الخمس', 'Five prayers completion bonus');
  static String get correctionWindow => tr('أيام تسجيل الأنشطة الفائتة', 'Days to record missed activities');
  static String get mosqueMax => tr('أقصى مكافآت المسجد يومياً', 'Maximum mosque bonuses per day');
  static String get achievementsOn => tr('الإنجازات والأوسمة', 'Achievements and badges');
  static String get holidays => tr('الإجازات', 'Holidays');
  static String get schoolDays => tr('أيام الدراسة', 'School days');
  static String get notificationsTitle => tr('الإشعارات', 'Notifications');
  static String get privacy => tr('الخصوصية والبيانات', 'Privacy and data');
  static String get theme => tr('المظهر', 'Appearance');
  static String get darkMode => tr('الوضع الليلي', 'Dark mode');
  static String get reduceMotion => tr('تقليل الحركة', 'Reduce motion');
  static String get basicNeedsNote =>
      tr('الاحتياجات الأساسية كالطعام والتعليم والرعاية الصحية والنوم والمحبة لا ترتبط بالنجوم أبداً. قدّم فقط المكافآت التي تستطيع الوفاء بها.', 'Basic needs such as food, education, health care, sleep and love are never tied to stars. Only offer rewards you can keep.');
  static String get pointsNoValue => tr('النجوم وحدات تشجيعية داخل العائلة، لا تُشترى ولا تُباع. عند اختيار مكافأة نقدية يقدّمها ولي الأمر بنفسه للطفل خارج التطبيق.', 'Stars are encouragement units inside the family and cannot be bought or sold. If you choose a cash reward, you give it to your child yourself, outside the app.');

  static List<String> get weekdays => [tr('الأحد', 'Sunday'), tr('الإثنين', 'Monday'), tr('الثلاثاء', 'Tuesday'), tr('الأربعاء', 'Wednesday'), tr('الخميس', 'Thursday'), tr('الجمعة', 'Friday'), tr('السبت', 'Saturday')];

  static Map<String, String> get ratings => {
    'excellent': tr('ممتاز', 'Excellent'),
    'very_good': tr('جيد جداً', 'Very good'),
    'good': tr('جيد', 'Good'),
    'needs_improvement': tr('يحتاج إلى تحسين', 'Needs improvement'),
  };

  static List<String> get behaviorCategories => [
    tr('احترام الآخرين', 'Respecting others'), tr('الصدق والأمانة', 'Honesty and trust'), tr('التعاون', 'Cooperation'), tr('تحمل المسؤولية', 'Taking responsibility'), tr('التحكم في الغضب', 'Controlling anger'), tr('مساعدة الآخرين', 'Helping others'),
  ];

  static Map<String, String> get kinds => {
    'once_daily': tr('مرة في اليوم', 'Once a day'),
    'multi_daily': tr('عدة مرات في اليوم', 'Several times a day'),
    'weekly': tr('أسبوعي', 'Weekly'),
    'monthly': tr('شهري', 'Monthly'),
    'occasional': tr('عند حدوثه (لكل مرة)', 'When it happens (each time)'),
    'weekdays': tr('أيام محددة', 'Specific days'),
    'one_time': tr('مرة واحدة', 'One time'),
    'duration': tr('حسب المدة', 'By duration'),
    'quantity': tr('حسب الكمية', 'By quantity'),
    'evaluated': tr('تقييم ولي الأمر', 'Parent rating'),
    'bonus': tr('مكافأة إضافية مشروطة', 'Conditional bonus'),
  };

  static Map<String, String> get txTypes => {
    'activity_credit': tr('إنجاز نشاط', 'Activity completed'),
    'daily_bonus': tr('مكافأة يومية', 'Daily bonus'),
    'achievement_bonus': tr('مكافأة إنجاز', 'Achievement bonus'),
    'manual_bonus': tr('مكافأة من ولي الأمر', 'Bonus from parent'),
    'game_bonus': tr('نجوم من اللعب', 'Stars from games'),
    'redemption_debit': tr('استبدال مكافأة', 'Reward redeemed'),
    'redemption_refund': tr('استرجاع نجوم', 'Stars returned'),
    'correction': tr('تصحيح', 'Correction'),
  };

  // Server error codes -> Arabic.
  static Map<String, String> get errors => {
    'FORBIDDEN': tr('ليست لديك صلاحية لهذا الإجراء.', 'You do not have permission for this action.'),
    'NOT_FOUND': tr('العنصر غير موجود.', 'Item not found.'),
    'INSUFFICIENT_POINTS': tr('الرصيد المتاح لا يكفي.', 'Not enough available stars.'),
    'LIMIT_REACHED': tr('تم الوصول إلى الحد المسموح.', 'The allowed limit has been reached.'),
    'DUPLICATE': tr('تم تسجيل هذا من قبل.', 'This was already recorded.'),
    'EXCUSED': tr('هذا النشاط معذور اليوم.', 'This activity is excused today.'),
    'NOT_SCHEDULED': tr('هذا النشاط غير مجدول لهذا اليوم.', 'This activity is not scheduled for this day.'),
    'FUTURE_DATE': tr('لا يمكن التسجيل لتاريخ لاحق.', 'You cannot record a future date.'),
    'DATE_OUT_OF_RANGE': tr('التاريخ خارج الفترة المسموح بها.', 'The date is outside the allowed period.'),
    'PARENT_ONLY': tr('يقيّم ولي الأمر هذا النشاط.', 'A parent rates this activity.'),
    'PRAYER_REQUIRED': tr('اختر الصلاة أولاً.', 'Choose the prayer first.'),
    'OUT_OF_STOCK': tr('نفدت كمية هذه المكافأة.', 'This reward is out of stock.'),
    'NOT_AVAILABLE': tr('هذه المكافأة غير متاحة حالياً.', 'This reward is not available right now.'),
    'INVALID_STATE': tr('تغيرت حالة الطلب. حدّث الصفحة.', 'The request changed. Refresh the page.'),
    'INVALID_CODE': tr('الرمز غير صحيح أو منتهي الصلاحية.', 'The code is wrong or has expired.'),
    'RATE_LIMITED': tr('محاولات كثيرة. حاول بعد 15 دقيقة.', 'Too many attempts. Try again in 15 minutes.'),
    'INVALID_PIN': tr('الرمز السري من 4 إلى 6 أرقام.', 'The PIN has 4 to 6 digits.'),
    'REASON_REQUIRED': tr('اكتب السبب.', 'Write the reason.'),
    'NOT_REVERSIBLE': tr('لا يمكن عكس هذه الحركة.', 'This transaction cannot be reversed.'),
    'ALREADY_REVERSED': tr('تم عكس هذه الحركة من قبل.', 'This transaction was already reversed.'),
    'ALREADY_MEMBER': tr('هذا الحساب مرتبط بعائلة بالفعل.', 'This account is already linked to a family.'),
    'PARENT_ACCOUNT': tr('هذا حساب ولي أمر. استخدم جهاز الطفل.', 'This is a parent account. Use the child\'s device.'),
    'OTHER_FAMILY': tr('هذا الجهاز مرتبط بعائلة أخرى.', 'This device is linked to another family.'),
    'INVALID_TIME_ZONE': tr('المنطقة الزمنية غير صحيحة.', 'Invalid time zone.'),
    'INVALID_INPUT': tr('تحقق من البيانات المدخلة.', 'Check the details you entered.'),
    'CONFIRMATION_MISMATCH': tr('اسم العائلة غير مطابق.', 'The family name does not match.'),
    'IDEMPOTENCY_CONFLICT': tr('تعارض في الطلب. حاول مرة أخرى.', 'Request conflict. Please try again.'),
    'LEDGER_IMMUTABLE': tr('لا يمكن تعديل سجل النجوم.', 'The star history cannot be changed.'),
    'network': tr('تعذر الاتصال بالإنترنت. حاول مرة أخرى.', 'No internet connection. Please try again.'),
    'invalid_credentials': tr('البريد الإلكتروني أو كلمة المرور غير صحيحة.', 'Wrong email or password.'),
    'email_not_confirmed': tr('لم يتم تأكيد البريد الإلكتروني بعد.', 'The email address has not been confirmed yet.'),
    'user_already_exists': tr('هذا البريد مسجل بالفعل.', 'This email is already registered.'),
    'weak_password': tr('كلمة المرور ضعيفة. استخدم 8 أحرف على الأقل وتتضمن رقماً واحداً على الأقل.', 'Weak password. Use at least 8 characters including at least one number.'),
    'session_expired': tr('انتهت الجلسة. سجّل الدخول من جديد.', 'Your session expired. Please sign in again.'),
    'GAME_OFF': tr('الألعاب متوقفة الآن. اطلب من والديك تشغيلها.', 'Games are switched off right now. Ask your parent to turn them on.'),
    'google_failed': tr('تعذّر تسجيل الدخول باستخدام Google. حاول مرة أخرى أو استخدم البريد وكلمة المرور.', 'Could not sign in with Google. Try again, or use your email and password.'),
    'unknown': tr('حدث خطأ غير متوقع. حاول مرة أخرى.', 'Something unexpected happened. Please try again.'),
  };
}
