import 'package:flutter/widgets.dart';

/// Localization (spec §33).
///
///   "Do not hard-code text directly inside components. Use localization."
///
/// Arabic is the default and the design baseline; English is secondary.
/// A plain class rather than generated ARB: the string set is small, and this
/// keeps the whole dictionary readable in one file during the MVP.
class Strings {
  const Strings(this.locale);

  final Locale locale;

  bool get isArabic => locale.languageCode == 'ar';

  static const supported = [Locale('ar'), Locale('en')];

  static Strings of(BuildContext context) =>
      Strings(Localizations.localeOf(context));

  String _(String ar, String en) => isArabic ? ar : en;

  // Brand
  String get appName => _('easy app', 'easy app');
  String get tagline => _('امسح، وادخل مباشرة', 'Scan, and enter directly');

  // Home (spec §5)
  /// Falls back to a nameless greeting rather than leaving a dangling comma,
  /// which is what a signed-out customer would otherwise see.
  String greeting(String? name) => (name == null || name.trim().isEmpty)
      ? _('صباح الخير', 'Good morning')
      : _('صباح الخير، $name', 'Good morning, $name');
  String get myStores => _('متاجري', 'My Stores');
  String get noStoresTitle => _('لا توجد متاجر بعد', 'No stores yet');
  String get noStoresHint => _(
        'امسح رمز QR الخاص بالمتجر\nلإضافة أول متجر لك.',
        'Scan a merchant QR code\nto add your first store.',
      );
  String get nextAppointment => _('الموعد القادم', 'Next appointment');
  String get lastVisit => _('آخر زيارة', 'Last visit');
  String get viewStore => _('عرض المتجر', 'View Store');
  String get bookAgain => _('احجز مرة أخرى', 'Book Again');
  String get scanQr => _('مسح رمز QR', 'Scan QR');

  // QR scanner (spec §6)
  String get scanTitle => _('امسح رمز المتجر', 'Scan store code');
  String get scanHint => _(
        'وجّه الكاميرا نحو رمز QR الخاص بالمتجر',
        'Point your camera at the store QR code',
      );
  String get enterCode => _('إدخال الرمز يدوياً', 'Enter code manually');
  String get storeCode => _('رمز المتجر', 'Store code');
  String get searchMenu => _('ابحث في المنيو', 'Search the menu');
  String get noResults => _('لا توجد نتائج', 'No results');
  String get invalidCode => _('لم نتمكن من العثور على متجر بهذا الرمز', 'No store found with that code');
  String get cannotReachServer => _('تعذّر الاتصال بالخادم', 'Cannot reach the server');
  String get cannotReachServerHint => _(
        'تحقق من اتصالك بالإنترنت ثم أعد المحاولة.',
        'Check your connection and try again.',
      );
  String get cameraPermission => _('نحتاج إذن الكاميرا للمسح', 'Camera access is needed to scan');

  // Auth (spec §34)
  String get phoneNumber => _('رقم الجوال', 'Mobile number');
  String get sendCode => _('إرسال الرمز', 'Send code');
  String get verifyCode => _('رمز التحقق', 'Verification code');
  String get verify => _('تحقق', 'Verify');
  String codeSentTo(String phone) => _('أرسلنا رمزاً إلى $phone', 'We sent a code to $phone');
  String get devCodeHint => _('وضع التجربة: الرمز 1111', 'Test mode: the code is 1111');
  String get resend => _('إعادة الإرسال', 'Resend');

  // Booking flow (spec §41)
  String get chooseService => _('اختر الخدمة', 'Choose a service');
  String get chooseServiceHint =>
      _('اختر الخدمة التي تريد حجزها', 'Pick the service you want to book');
  String get allServices => _('الكل', 'All');
  String get chooseStaff => _('اختر الموظف', 'Choose a staff member');
  String get chooseStaffHint =>
      _('اختر من يقدّم لك الخدمة', 'Pick who will serve you');
  String get orChooseSpecific => _('أو اختر موظفاً محدداً', 'or pick someone specific');
  String get recommended => _('الأسرع', 'Fastest');
  String get anyStaffHint =>
      _('أقرب موعد متاح', 'Gets you the earliest appointment');
  String get chooseBranch => _('اختر الفرع', 'Choose a branch');
  String get chooseDate => _('اختر التاريخ', 'Choose a date');
  String get chooseDateTime => _('اختر الموعد', 'Choose a time');
  String get tryAnotherDay => _('جرّب يوماً آخر', 'Try another day');
  String get chooseTime => _('اختر الوقت', 'Choose a time');
  String slotsAvailable(int n) => _('$n موعد متاح', '$n times available');
  String get morning => _('صباحاً', 'Morning');
  String get afternoon => _('ظهراً', 'Afternoon');
  String get evening => _('مساءً', 'Evening');
  String get today => _('اليوم', 'Today');
  String get tomorrow => _('غداً', 'Tomorrow');
  String get addNotes => _('ملاحظات (اختياري)', 'Notes (optional)');
  String get payment => _('الدفع', 'Payment');
  String get payAtStore => _('الدفع في الفرع', 'Pay at the store');
  String get payAtStoreHint => _(
        'ستدفع عند وصولك للفرع.',
        'You will pay when you arrive.',
      );
  String get confirmBooking => _('تأكيد الحجز', 'Confirm booking');
  String get serviceLabel => _('الخدمة', 'Service');
  String get staffLabel => _('الموظف', 'Staff');
  String get branchLabel => _('الفرع', 'Branch');
  String get notesLabel => _('ملاحظات', 'Notes');
  String get total => _('الإجمالي', 'Total');
  String get subtotal => _('المجموع الفرعي', 'Subtotal');
  String get deliveryFeeLabel => _('رسوم التوصيل', 'Delivery fee');
  String get vat => _('ضريبة القيمة المضافة', 'VAT');
  String get taxInvoice => _('الفاتورة الضريبية', 'Tax invoice');
  String get taxNumberLabel => _('الرقم الضريبي', 'VAT no.');
  String get simplifiedTaxInvoice => _('فاتورة ضريبية مبسطة', 'Simplified Tax Invoice');
  String get invoiceNo => _('رقم الفاتورة', 'Invoice no.');
  String get invoiceDate => _('تاريخ الفاتورة', 'Invoice date');
  String get crLabel => _('سجل تجاري رقم', 'CR no.');
  String get addressLabel => _('العنوان', 'Address');
  String get customerInfo => _('معلومات العميل', 'Customer information');
  String get fullName => _('الاسم الكامل', 'Full name');
  String get phone => _('الهاتف', 'Phone');
  String get productsInfo => _('معلومات المنتجات', 'Products');
  String get orderDetails => _('تفاصيل الطلب', 'Order details');
  String get totalExclVat => _('إجمالي المبلغ غير شامل الضريبة', 'Total (excl. VAT)');
  String get totalVat => _('إجمالي ضريبة القيمة المضافة', 'Total VAT');
  String get totalInclVat => _('إجمالي شامل القيمة المضافة', 'Total (incl. VAT)');
  String get sar => _('ر.س', 'SAR');
  String get paymentMethod => _('طريقة الدفع', 'Payment method');
  String get payOnPickup => _('الدفع عند الاستلام', 'Pay on pickup');
  String get productName => _('اسم المنتج', 'Product');
  String get qtyShort => _('الكمية', 'Qty');
  String get taxableAmount => _('المبلغ الخاضع للضريبة', 'Taxable amount');
  String get inclVat => _('شامل القيمة المضافة', 'Incl. VAT');
  String get viewInvoice => _('عرض الفاتورة', 'View invoice');
  String get discountCode => _('كود الخصم', 'Discount code');
  String get apply => _('تطبيق', 'Apply');
  String get change => _('تغيير', 'Change');
  String get addDeliveryAddress => _('أضف عنوان التوصيل من حسابك', 'Add a delivery address in your account');
  String get missingSlot => _(
        'لم يتم اختيار وقت. ارجع خطوة واختر موعداً.',
        'No time selected. Go back a step and pick one.',
      );
  String get anyStaff => _('أي موظف متاح', 'Any available staff');
  String get noSlots => _('لا توجد أوقات متاحة في هذا اليوم', 'No times available on this day');
  String get bookingConfirmed => _('تم تأكيد حجزك', 'Booking confirmed');
  String get bookingReference => _('رقم الحجز', 'Booking reference');
  String get slotTaken => _('عذراً، تم حجز هذا الوقت للتو. اختر وقتاً آخر.', 'Sorry, that time was just booked. Please choose another.');
  String get backToHome => _('العودة للرئيسية', 'Back to home');
  String get backToStore => _('العودة للمتجر', 'Back to store');

  /// Shown when the booking request fails for a reason the SERVER did not
  /// describe — a timeout, no connection, an unexpected exception. The raw
  /// text in those cases is English transport detail, or worse
  /// ("Instance of 'TypeError'"), which is not something to put in front of a
  /// customer.
  String get discardBookingTitle => _('إلغاء الحجز؟', 'Discard this booking?');
  String get discardBookingBody => _(
        'ستفقد ما اخترته حتى الآن.',
        "You'll lose what you've chosen so far.",
      );
  String get keepBooking => _('متابعة الحجز', 'Keep booking');
  String get discardBooking => _('خروج', 'Discard');

  String get bookingFailed => _(
        'تعذّر إتمام الحجز. تحقق من اتصالك وحاول مرة أخرى.',
        'Could not complete the booking. Check your connection and try again.',
      );

  // Storefront tabs
  String get servicesTab => _('الخدمات', 'Services');
  String get myBookingsTab => _('حجوزاتي', 'My bookings');
  String get noBookingsHere => _('لا توجد حجوزات في هذا المتجر', 'No bookings at this store yet');
  String get noBookingsHereHint => _(
        'اختر خدمة من الأعلى لحجز أول موعد لك.',
        'Pick a service above to book your first appointment.',
      );
  String get upcomingSection => _('القادمة', 'Upcoming');
  String get pastSection => _('السابقة', 'Past');
  String get bookNow => _('احجز الآن', 'Book now');
  String get from => _('من', 'from');
  String get noServices => _('لا توجد خدمات متاحة حالياً', 'No services available right now');
  String get callStore => _('اتصل', 'Call');

  // Storefront header
  String get verified => _('موثّق', 'Verified');
  String get openNow => _('مفتوح الآن', 'Open now');
  String get closedNow => _('مغلق الآن', 'Closed');
  String get workingHours => _('أوقات العمل', 'Working hours');
  String get location => _('الموقع', 'Location');
  String get viewOnMap => _('عرض على الخريطة', 'View on map');
  String get branchesAndLocations => _('الفروع والمواقع', 'Branches & locations');
  String get openInMaps => _('فتح في الخرائط', 'Open in Maps');
  String get bookAppointment => _('احجز موعداً', 'Book Appointment');

  // Restaurant menu / cart (RestaurantEngine, R2)
  String get menuTab => _('المنيو', 'Menu');
  String get productsTitle => _('المنتجات', 'Products');
  String get menuSectionsTitle => _('أصناف القائمة', 'Menu');
  String caloriesLabel(int n) => _('$n سعرة', '$n cal');
  String get featuredSection => _('الأكثر مبيعاً', 'Best sellers');
  String get menuItemsHead => _('أصناف القائمة', 'Menu items');
  String get viewCart => _('عرض السلة', 'View cart');
  String get eveningGreeting => _('مساء الخير', 'Good evening');
  String get addToCart => _('أضف للسلة', 'Add to cart');
  String get cart => _('السلة', 'Cart');
  String get emptyCart => _('سلتك فارغة', 'Your cart is empty');
  String get emptyCartHint => _('تصفّح المنيو وأضف ما يعجبك.', 'Browse the menu and add what you like.');
  String get orderTotal => _('الإجمالي', 'Total');
  String get reviewOrder => _('مراجعة الطلب', 'Review order');
  String get required => _('مطلوب', 'Required');
  String get optional => _('اختياري', 'Optional');
  String chooseUpTo(int n) => _('اختر حتى $n', 'Choose up to $n');
  String chooseExactly(int n) => _('اختر $n', 'Choose $n');
  String get quantity => _('الكمية', 'Quantity');
  String addForPrice(String price) => _('أضف · $price', 'Add · $price');
  String get menuEmpty => _('لا يوجد منيو بعد', 'No menu yet');
  String get menuEmptyHint => _('لم يضِف المطعم أي أصناف حتى الآن.', 'This restaurant has not added any items yet.');
  String itemsInCart(int n) => _('$n في السلة', '$n in cart');
  String get remove => _('حذف', 'Remove');
  String get removeStore => _('إزالة', 'Remove');
  String get storeOpen => _('مفتوح', 'Open');
  String get storeClosed => _('مغلق', 'Closed');
  String get storeRemoved => _('تمت الإزالة من قائمتك', 'Removed from your list');
  String get placeOrder => _('إتمام الطلب', 'Place order');
  String get fulfillmentPickup => _('استلام', 'Pickup');
  String get fulfillmentDineIn => _('داخل المطعم', 'Dine-in');
  String get fulfillmentDelivery => _('توصيل', 'Delivery');
  String get fulfillmentCurbside => _('من السيارة', 'Curbside');
  String get pickupBranch => _('فرع الاستلام', 'Pickup branch');
  String get selectBranch => _('اختر الفرع', 'Choose a branch');
  String get selectBranchRequired => _('اختر الفرع أولاً', 'Choose a branch first');
  String get orderNow => _('اطلب الآن', 'Order now');
  String get storeGreeting => _('مرحباً بك 👋', 'Welcome 👋');
  String get orderCode => _('كود', 'Code');
  String get callRestaurant => _('اتصال', 'Call');
  String get orderMinutes => _('دقيقة', 'min');
  String fulfillmentLabel(String type) => switch (type) {
        'delivery' => _('توصيل', 'Delivery'),
        'curbside' => _('استلام من السيارة', 'Curbside pickup'),
        'dine_in' => _('داخل المطعم', 'Dine-in'),
        _ => _('استلام من الفرع', 'Pickup'),
      };
  String get tableNumber => _('رقم الطاولة', 'Table number');
  String get partySize => _('عدد الأشخاص', 'Party size');
  String get selectPartySize => _('حدد عدد الأشخاص', 'Select party size');
  String get select => _('تحديد', 'Select');
  String get partySizeRequired => _('حدد عدد الأشخاص أولاً', 'Choose the number of people first');
  /// Arabic person-count with correct dual/plural forms.
  String partySizeLabel(int n) {
    if (!isArabic) return '$n ${n == 1 ? 'person' : 'people'}';
    if (n == 1) return 'شخص واحد';
    if (n == 2) return 'شخصان';
    if (n <= 10) return '$n أشخاص';
    return '$n شخصاً';
  }
  String get orderNotesHint => _('ملاحظات على الطلب (اختياري)', 'Order notes (optional)');
  String get orderPlaced => _('تم استلام طلبك', 'Order received');
  String orderReference(String ref) => _('رقم الطلب $ref', 'Order $ref');
  String get orderFailed => _('تعذّر إتمام الطلب. حاول مرة أخرى.', 'Could not place the order. Please try again.');
  String get sendingOrder => _('جارٍ إرسال الطلب…', 'Sending your order…');
  String get verifyingOrder => _('نتحقق من حالة الطلب…', 'Checking your order…');
  String get checkoutConnectionUnknown => _(
        'ضعف الاتصال منع تأكيد الطلب، ولم نُنشئ طلبًا مكررًا. تحقّق من اتصالك وحاول مرة أخرى.',
        'A weak connection stopped us from confirming — no duplicate order was created. Check your connection and try again.',
      );
  String get orderReceivedHint =>
      _('سنعلمك فور قبول المطعم لطلبك.', 'We\'ll notify you as soon as the restaurant accepts it.');
  String get sessionExpiredTitle => _('انتهت جلسة الدخول', 'You were signed out');
  String get sessionExpiredHint =>
      _('سجّل الدخول من جديد لتظهر متاجرك وطلباتك.', 'Sign in again to see your stores and orders.');
  String get waitingAcceptTitle => _('بانتظار قبول المطعم', 'Waiting for the restaurant');
  String get waitingAcceptHint => _(
        'المطعم يراجع طلبك الآن، وسيبدأ التجهيز فور القبول.',
        'The restaurant is reviewing your order and will start once it\'s accepted.',
      );
  String get trackOrder => _('تتبّع الطلب', 'Track order');
  String get track => _('تتبّع', 'Track');
  String get reorder => _('إعادة الطلب', 'Reorder');
  String get reorderUnavailable =>
      _('لم تعد أصناف هذا الطلب متوفرة', 'This order\'s items are no longer available');
  String get myOrders => _('طلباتي', 'My orders');
  String get noOrders => _('لا توجد طلبات بعد', 'No orders yet');
  String get orderAgain => _('اطلب نفس الطلب', 'Order the same');
  String get reorderLast => _('كرّر آخر طلب', 'Reorder your last');
  String get orderDelivered => _('تم التوصيل', 'Delivered');
  String get orderReceived => _('تم الاستلام', 'Received');
  String get orderPreparing => _('قيد التحضير', 'Preparing');
  String get myAccount => _('حسابي', 'My account');
  String get myAddresses => _('عناويني', 'My addresses');
  String get help => _('المساعدة', 'Help');
  String get signOut => _('تسجيل الخروج', 'Sign out');
  String get needHelp => _('تحتاج مساعدة؟', 'Need help?');
  String get helpBody => _('فريق المطعم جاهز للرد على استفساراتك.', 'The restaurant team is ready to help.');
  String get contactRestaurant => _('تواصل مع المطعم', 'Contact the restaurant');
  String get manageLocations => _('إدارة المواقع', 'Manage locations');
  String get noSavedLocations => _('لا توجد مواقع محفوظة', 'No saved locations');
  String get noSavedLocationsHint => _('أضف موقعك لتسهيل عملية التوصيل', 'Add your location to speed up delivery');
  String get addLocation => _('إضافة موقع جديد', 'Add a location');
  String get addressHint => _('العنوان (الحي، الشارع)', 'Address (district, street)');
  String get addressDetailsHint => _('تفاصيل إضافية: رقم المبنى، الدور، علامة مميزة', 'Building no., floor, landmark');
  String get save => _('حفظ', 'Save');
  String get labelHome => _('المنزل', 'Home');
  String get labelWork => _('العمل', 'Work');
  String get labelOther => _('آخر', 'Other');
  String get defaultLabel => _('افتراضي', 'Default');
  String get pinYourLocation => _('حدّد موقعك', 'Set your location');
  String get dragMapHint => _('اسحب الخريطة لتحديد الموقع بدقة', 'Drag the map to pinpoint your location');
  String get confirmLocation => _('تأكيد الموقع', 'Confirm location');
  String get locating => _('جاري تحديد العنوان…', 'Finding address…');
  String get homeTab => _('الرئيسية', 'Home');
  String get notifications => _('الإشعارات', 'Notifications');
  String get noNotifications => _('لا توجد إشعارات', 'No notifications');
  String get myCars => _('سياراتي', 'My cars');
  String get noCars => _('ما عندك سيارات محفوظة', 'No saved cars');
  String get noCarsHint => _('أضف سيارتك عشان نعرف كيف نطلع لك طلبك', 'Add your car so we can find you');
  String get addCar => _('إضافة سيارة جديدة', 'Add a car');
  String get chooseBrand => _('اختر الماركة', 'Choose the brand');
  String get carColorLabel => _('لون السيارة', 'Car colour');
  String get plateLettersLabel => _('حروف اللوحة', 'Plate letters');
  String get plateNumbersLabel => _('أرقام اللوحة', 'Plate numbers');
  String get saveCar => _('حفظ السيارة', 'Save the car');
  String get addCarForCurbside => _('أضف سيارة من حسابك للاستلام من السيارة', 'Add a car in your account for curbside');
  String prepTime(int minutes) => _('وقت التحضير المتوقع $minutes دقيقة', 'Estimated $minutes min');
  String get orderStatusPlaced => _('بانتظار قبول المطعم', 'Waiting for the restaurant');
  String get orderStatusAccepted => _('تم قبول طلبك', 'Order accepted');
  String get orderStatusPreparing => _('يُحضّر الآن', 'Being prepared');
  String get orderStatusReady => _('جاهز للاستلام', 'Ready for pickup');
  String get orderStatusCompleted => _('تم التسليم', 'Completed');
  // Delivery-specific steps.
  String get orderStatusReadyDelivery => _('جاهز، بانتظار السائق', 'Ready, waiting for the driver');
  String get orderStatusOutForDelivery => _('السائق في الطريق إليك', 'On its way to you');
  // Grocery (supermarket) storefront + order flow.
  String get groceryWelcome => _('أهلاً بك 👋', 'Welcome back! 👋');
  String get groceryHeroTitle => _('احتياجاتك اليومية', 'Your Everyday');
  String get groceryHeroAccent => _('تصلك إلى بابك', 'Essentials, Delivered');
  String get groceryHeroHint => _('خضار، بقالة، ومنتجات طازجة بلمسة واحدة.', 'Groceries, fresh produce & more at your fingertips.');
  String get grocerySearchHint => _('ابحث عن منتج…', 'Search for products…');
  String get groceryCategories => _('الأقسام', 'Categories');
  String get groceryBestSellers => _('الأكثر مبيعاً', 'Best Sellers');
  String get groceryAllProducts => _('كل المنتجات', 'All products');
  String get shopNow => _('تسوّق الآن', 'Shop now');
  String get groceryPromoKicker => _('عرض خاص', 'Special offer');
  // v3 design (Figma "Supermarket – Home v3").
  String get groceryGoodMorning => _('صباح الخير 👋', 'Good morning 👋');
  String get groceryGoodEvening => _('مساء الخير 👋', 'Good evening 👋');
  String get groceryWhatToday => _('ماذا تحتاج اليوم؟', 'What do you need today?');
  String get grocerySearchPlaceholder =>
      _('ناقصك شي؟ خضار، خبز، منظفات.. وأكثر', 'Missing something? Veg, bread, cleaning… and more');
  String get groceryShopByCategory => _('تسوق حسب القسم', 'Shop by category');
  String get groceryTodayOffers => _('عروض اليوم', "Today's offers");
  String get groceryOfferTag => _('عرض اليوم', "Today's deal");
  String get groceryOrderNow => _('اطلب الآن', 'Order now');

  // Product details sheet (Figma "Supermarket – Product Details (Bottom Sheet)").
  String get groceryInStock => _('متوفر', 'In stock');
  String get groceryOutOfStock => _('غير متوفر', 'Out of stock');
  String groceryDiscountTag(int percent) => _('خصم $percent%', '$percent% off');
  String groceryPrepWithin(int minutes) => _('تجهيز خلال $minutes دقيقة', 'Ready in $minutes min');
  String get groceryFullDetails => _('عرض التفاصيل الكاملة', 'Show full details');
  String get groceryHideDetails => _('إخفاء التفاصيل', 'Hide details');
  String get grocerySimilarProducts => _('منتجات مشابهة', 'Similar products');

  /// Home: the customer's previously ordered products (Figma "Order Again").
  String get groceryOrderAgain => _('اطلب مرة ثانية', 'Order again');

  // The stores map (Figma "Supermarket – Stores 3D Map").
  String get mapTitle => _('خريطة الحي', 'Neighbourhood map');
  String get mapYourLocation => _('موقعك الحالي', 'Your location');
  String get mapPickLocation => _('حدد موقعك', 'Set your location');
  String get mapAll => _('الكل', 'All');
  String get mapShopFromStore => _('تسوق من المتجر', 'Shop this store');
  String mapOpenUntil(String time) => _('مفتوح حتى $time', 'Open until $time');
  String get mapOpenNow => _('مفتوح الآن', 'Open now');
  String get mapClosedNow => _('مغلق الآن', 'Closed now');
  String mapDeliveryMinutes(int minutes) => _('توصيل $minutes د', 'Delivery $minutes min');
  String mapKm(double km) => _('${km.toStringAsFixed(1)} كم', '${km.toStringAsFixed(1)} km');
  String get mapNoStores => _('لا توجد متاجر مسجلة قريبة منك بعد', 'No registered stores near you yet');
  String get mapLoadFailed => _('تعذر تحميل المتاجر', 'Could not load the stores');
  String get mapToggle3d => _('3D', '3D');
  String get mapToggle2d => _('2D', '2D');
  // v2 (Figma "Main App – Stores 3D Map v2" / "Stores List View").
  String get mapFilterOffers => _('عروض', 'Offers');
  String get mapFilterOpenNow => _('مفتوح الآن', 'Open now');
  String get mapOfferBadge => _('خصم', 'Sale');
  String mapDiscountTag(int percent) => _('خصم $percent%', '$percent% off');
  String mapClosedOpensAt(String time) => _('مغلق • يفتح $time', 'Closed • opens $time');
  String mapOpensAt(String time) => _('يفتح $time', 'opens $time');
  String get mapClosed => _('مغلق', 'Closed');
  String get mapListView => _('عرض كقائمة', 'List view');
  String get mapMapView => _('عرض الخريطة', 'Show map');
  String get mapStoresInYourArea => _('المتاجر في حيّك', 'Stores in your area');

  /// Used instead of [mapStoresInYourArea] when the nearest registered store
  /// is not in the customer's own neighbourhood and the search had to widen.
  String get mapNearestStores => _('أقرب المتاجر إليك', 'The stores nearest you');
  String mapStoresOpenSummary(int total, int open) => _('$total متجر • $open مفتوح الآن', '$total stores • $open open now');
  String get mapSortNearest => _('الأقرب', 'Nearest');
  String get mapDeliveryLabel => _('توصيل', 'Delivery');
  String get mapMinOrderLabel => _('الحد الأدنى', 'Min. order');
  String get mapDeliveryFeeLabel => _('رسوم التوصيل', 'Delivery fee');
  String get mapEtaLabel => _('يوصل لك خلال', 'Arrives in');
  String mapMinutesShort(int minutes) => _('$minutes د', '$minutes min');
  String get mapFree => _('مجاني', 'Free');
  String get mapMostOrdered => _('الأكثر طلبًا', 'Most ordered');
  String get mapEnterStore => _('دخول المتجر', 'Enter store');
  String get mapAddToMyStores => _('أضف إلى متاجري', 'Add to My Stores');
  String get mapInMyStores => _('في متاجري', 'In My Stores');
  String mapAddedToMyStores(String store) => _('تمت إضافة $store إلى متاجري', '$store added to My Stores');
  String get mapSignInToAdd => _('سجّل الدخول وسيُضاف المتجر إلى متاجري', 'Sign in and the store will be added to My Stores');
  String get mapAddFailed => _('تعذّرت إضافة المتجر', 'Could not add the store');
  String mapTypeLabel(String type) => switch (type) {
        'supermarket' => _('سوبرماركت', 'Supermarkets'),
        'restaurant' => _('مطاعم', 'Restaurants'),
        'beauty_wellness' => _('صالونات وتجميل', 'Beauty & wellness'),
        _ => type,
      };
  String get groceryDeliverTo => _('التوصيل إلى', 'Deliver to');
  String get groceryChooseLocation => _('حدد موقع التوصيل', 'Set delivery location');
  String groceryCategoriesSummary(int categories, int products) =>
      _('$categories أقسام • $products منتج', '$categories categories • $products products');
  String groceryProductsCount(int n) => _('$n منتج', '$n products');
  String groceryGroupsSummary(int groups, int products) => _(
        '$groups قسم • أكثر من ${_thousands(products)} منتج',
        '$groups departments • over ${_thousands(products)} products',
      );
  String groceryGroupsCount(int n) => _('$n قسم', '$n departments');
  String get groceryAllCategories => _('كل الأقسام', 'All departments');
  String get groceryFreshDaily => _('طازج يوميًا', 'Fresh daily');
  String get groceryShopNow => _('تسوق الآن', 'Shop now');
  String groceryProductsCountShort(int n) => _('${_thousands(n)} منتج', '${_thousands(n)} products');

  static String _thousands(int n) {
    final digits = n.toString();
    final out = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
      out.write(digits[i]);
    }
    return out.toString();
  }
  String groceryItemsCount(int n) => _(n == 1 ? 'منتج واحد' : '$n منتجات', n == 1 ? '1 item' : '$n items');
  String groceryLoadMore(int remaining) => _('عرض المزيد ($remaining منتج)', 'Show more ($remaining products)');
  String get groceryAllChip => _('الكل', 'All');
  String get grocerySortBestSelling => _('الأكثر مبيعاً', 'Best selling');
  String get grocerySortPriceLow => _('السعر: من الأقل', 'Price: low to high');
  String get grocerySortPriceHigh => _('السعر: من الأعلى', 'Price: high to low');
  String get grocerySortDiscount => _('أعلى خصم', 'Biggest discount');
  String get grocerySortBy => _('ترتيب حسب', 'Sort by');
  String get groceryRecentSearches => _('عمليات البحث الأخيرة', 'Recent searches');
  String get clearAll => _('مسح الكل', 'Clear all');
  String get groceryMostRequested => _('الأكثر طلباً 🔥', 'Most requested 🔥');
  String get grocerySuggested => _('مقترحة لك', 'Suggested for you');
  String get grocerySearchFieldHint => _('ابحث عن منتج أو قسم...', 'Search a product or category...');
  String groceryPromoUpTo(int p) => _('خصم حتى $p%', 'Up to $p% Off');
  String groceryPromoOn(String category) => _('على $category', 'On $category');
  String get groceryPromoFreshTitle => _('طازج كل يوم', 'Fresh every day');
  String get groceryFastDelivery => _('توصيل سريع', 'Fast delivery');
  String get groceryFastDeliveryHint => _('يصلك خلال دقائق', 'At your door in minutes');
  String get groceryBestPrices => _('أفضل الأسعار', 'Best prices');
  String get groceryBestPricesHint => _('خصومات حصرية', 'Exclusive deals');
  String get groceryFresh => _('طازج 100%', '100% fresh');
  String get groceryFreshHint => _('جودة تثق بها', 'Quality you can trust');
  String discountBadge(int p) => _('خصم $p%', '$p% OFF');
  String get soldOut => _('نفد', 'Sold out');
  String get categoriesTab => _('الأقسام', 'Categories');
  String get cashOnDelivery => _('الدفع عند الاستلام', 'Cash on delivery');
  String cashOnDeliveryAmount(String amount) => _('ادفع $amount ر.س نقداً أو بالشبكة عند الاستلام', 'Pay SAR $amount in cash or by card on delivery');
  String get groceryDeliveryOnly => _('توصيل إلى عنوانك', 'Delivered to your address');
  String get groceryStatusPlaced => _('تم استلام طلبك', 'Order received');
  String get groceryStatusPreparing => _('جاري التحضير', 'Preparing your order');
  String get groceryStatusOutForDelivery => _('جاري التوصيل', 'Out for delivery');
  String get groceryStatusDelivered => _('تم الإيصال', 'Delivered');
  String get groceryWaitingHint => _('سيبدأ المتجر تحضير طلبك خلال لحظات.', 'The store will start preparing your order shortly.');
  String get driverLabel => _('السائق', 'Driver');
  String get driverOnTheWay => _('في الطريق', 'On the way');
  String get waitingDriverLocation => _('بانتظار موقع السائق…', 'Waiting for the driver\'s location…');
  String etaMinutes(int m) => _('يصل خلال ~$m دقيقة', 'Arrives in ~$m min');
  // Distance & delivery pricing.
  String kmAway(String km) => _('يبعد $km كم', '$km km away');
  String metersAway(int m) => _('يبعد $m م', '$m m away');
  String get nearest => _('الأقرب', 'Nearest');
  String deliveryDistanceFee(String km) => _('المسافة $km كم', 'Distance $km km');
  String get deliveryFeeCalculating => _('جارٍ حساب رسوم التوصيل…', 'Calculating the delivery fee…');
  String outOfDeliveryRange(String km, String max) => _(
        'عنوانك يبعد $km كم — التوصيل متاح حتى $max كم من هذا الفرع.',
        'Your address is $km km away — delivery reaches $max km from this branch.',
      );
  String get outOfDeliveryRangeShort => _('العنوان خارج نطاق التوصيل', 'Address is outside the delivery range');
  String minOrderNotMet(String amount) => _(
        'الحد الأدنى للتوصيل $amount ر.س',
        'Minimum order for delivery is SAR $amount',
      );
  String get orderStatusRejected => _('رُفض الطلب', 'Order rejected');
  String get orderStatusCancelled => _('أُلغي الطلب', 'Order cancelled');
  String get cancelOrder => _('إلغاء الطلب', 'Cancel order');
    String get orderComingSoon => _(
        'إتمام الطلب سيتوفر قريباً — هذه مراجعة لسلتك.',
        'Checkout is coming soon — this is a review of your cart.',
      );
  String get popularServices => _('الخدمات', 'Services');
  String get seeAll => _('عرض الكل', 'See All');
  String get share => _('مشاركة', 'Share');
  String get copied => _('تم نسخ الرابط', 'Link copied');
  String get womenOnly => _('نساء فقط', 'Women Only');
  String get menOnly => _('رجال فقط', 'Men Only');
  String get multipleBranches => _('عدة فروع', 'Multiple branches');
  String fromPrice(String amount) => _('من $amount', 'From $amount');

  // Bookings
  String get myBookings => _('حجوزاتي', 'My bookings');
  String get upcoming => _('القادمة', 'Upcoming');
  String get past => _('السابقة', 'Past');
  String get cancelBooking => _('إلغاء الحجز', 'Cancel booking');
  String get reschedule => _('تغيير الموعد', 'Reschedule');
  String get noBookings => _('لا توجد حجوزات', 'No bookings');

  // Common
  String get next => _('التالي', 'Next');
  String get back => _('رجوع', 'Back');
  String get cancel => _('إلغاء', 'Cancel');
  String get confirm => _('تأكيد', 'Confirm');
  String get retry => _('إعادة المحاولة', 'Retry');

  /// The availability request failed — named specifically so the customer
  /// knows the TIMES failed to load, not the store or their booking.
  String get availabilityError => _(
        'تعذّر تحميل الأوقات المتاحة. حاول مرة أخرى.',
        'Unable to load available times. Please try again.',
      );
  String get loading => _('جارٍ التحميل…', 'Loading…');
  String get error => _('حدث خطأ', 'Something went wrong');
  String get offline => _('لا يوجد اتصال بالإنترنت', 'No internet connection');
  String get currency => _('ر.س', 'SAR');
  String minutes(int n) => _('$n دقيقة', '$n min');
  // Compact prep-time label for dish cards (Jahez-style): "15 د".
  String minShort(int n) => _('$n د', '$n min');
  String get close => _('إغلاق', 'Close');

  // Smart shopping list (supermarket): one text, many products, one add.
  String get smartListTitle => _('قائمة التسوق الذكية', 'Smart shopping list');
  String get smartListEntryTitle => _('اكتب قائمتك كاملة مرة واحدة', 'Type your whole list at once');
  String get smartListEntrySubtitle => _('نجد لك المنتجات وتضيفها للسلة بضغطة', 'We find the products, you add them in one tap');
  String get smartListHint => _('اكتب قائمة مشترياتك هنا...', 'Type your shopping list here...');
  String get smartListExample => _(
        'مثال: حليب المراعي 2 لتر، رز أبو كاس 5 كيلو، 3 علب تونة، كيلوين موز، بيض 30 حبة',
        'e.g. Almarai milk 2 L, Abu Kass rice 5 kg, 3 cans of tuna, 2 kg bananas, 30 eggs',
      );
  String get smartListSearch => _('ابحث عن المنتجات', 'Find the products');
  String get smartListWorking => _('نقرأ قائمتك ونبحث في المتجر…', 'Reading your list and searching the store…');
  String get smartListMatched => _('منتجات مطابقة', 'Matched products');
  String get smartListAlternatives => _('بدائل مقترحة', 'Suggested alternatives');
  String get smartListUnmatched => _('غير متوفر / لم نجده', 'Unavailable / not found');
  String get smartListNoMatch => _('لم نجد هذا المنتج في المتجر', 'We could not find this product in the store');
  String get smartListOnlySoldOut => _('المنتج المطابق نفد من المخزون', 'The matching product is sold out');
  String get smartListHigh => _('مطابق', 'Exact');
  String get smartListMedium => _('قريب', 'Close');
  String smartListAltReason(String reason) => switch (reason) {
        'brand' => _('علامة أخرى', 'Other brand'),
        'size' => _('حجم آخر', 'Other size'),
        _ => _('بديل مشابه', 'Similar'),
      };
  String smartListRequested(String request) => _('طلبت: $request', 'You asked for: $request');
  String smartListOtherOptions(int n) => _('$n خيارات أخرى', '$n other options');
  String get smartListSelectAll => _('تحديد الكل', 'Select all');
  String get smartListClearAll => _('إلغاء التحديد', 'Clear selection');
  String smartListSelectedCount(int n) => _('$n منتج محدد', '$n selected');
  String get smartListAddSelected => _('إضافة المنتجات المحددة للسلة', 'Add selected products to cart');
  String smartListAdded(int n) => _('تمت إضافة $n منتج إلى السلة', 'Added $n products to the cart');
  String get smartListAddedHint => _('راجع الكميات ثم أتمم الطلب', 'Review the quantities, then check out');
  String get smartListEditList => _('تعديل القائمة', 'Edit list');
  String smartListSummary(int matched, int alternatives, int missing) =>
      _('$matched مطابق · $alternatives بدائل · $missing غير متوفر', '$matched matched · $alternatives alternatives · $missing missing');
  String get smartListEmptyInput => _('اكتب منتجاً واحداً على الأقل.', 'Type at least one product.');
  String get smartListTooLongInput => _('القائمة طويلة جداً (الحد 2000 حرف).', 'The list is too long (2000 characters max).');
  String get smartListFailed => _('تعذّر قراءة القائمة. تحقق من الاتصال وحاول مرة أخرى.', 'Could not read the list. Check your connection and try again.');
  String get smartListPriceNote => _('الأسعار والتوفر من المتجر الآن، ويُعاد التحقق عند إتمام الطلب.', 'Prices and stock are live and re-checked at checkout.');

  // Supermarket order tracking (the owner's Figma "Order Tracking" frames).
  String trackingOrderLine(String ref, String when) => _('طلب #$ref · $when', 'Order #$ref · $when');
  String get yesterday => _('أمس', 'Yesterday');
  String get trackingHelp => _('مساعدة', 'Help');
  String get trackingHelpTitle => _('تحتاج مساعدة؟', 'Need help?');
  String get trackingPlacedTitle => _('استلمنا طلبك', 'We have your order');
  String get trackingPlacedHint => _('سيبدأ المتجر تجهيز طلبك خلال لحظات', 'The store will start preparing it shortly');
  String get trackingPreparingTitle => _('نجهّز طلبك بكل حب', 'Preparing your order with care');
  String get trackingPreparingHint => _('فريقنا يختار لك أطيب المنتجات ويغلّفها بعناية لتصلك طازجة', 'Our team is picking the best products and packing them fresh for you');
  String get trackingOnTheWayTitle => _('طلبك في الطريق إليك', 'Your order is on its way');
  String get trackingOnTheWayHintCash => _('انطلق المندوب من المتجر، جهّز المبلغ نقدًا لاستلام طلبك', 'The driver has left the store. Have the cash ready');
  String get trackingOnTheWayHint => _('انطلق المندوب من المتجر وسيصلك قريبًا', 'The driver has left the store and will be with you soon');
  String get trackingDeliveredTitle => _('وصل طلبك بالسلامة!', 'Your order has arrived!');
  String get trackingDeliveredHint => _('تم تسليم طلبك، بالهناء والعافية', 'Delivered. Enjoy!');
  String get trackingCancelledTitle => _('تم إلغاء الطلب', 'Order cancelled');
  String get trackingRejectedTitle => _('تعذّر قبول الطلب', 'The store could not take this order');
  String get trackingCancelledHint => _('لم يُخصم أي مبلغ منك', 'Nothing has been charged');
  String get trackingStatSarOnDelivery => _('ر.س عند الاستلام', 'SAR on delivery');
  String get trackingStatSarCash => _('ر.س نقدًا', 'SAR in cash');
  String get trackingStatItems => _('منتج', 'items');
  String get trackingStatExpected => _('الوقت المتوقع', 'Expected time');
  String get trackingStatArrival => _('موعد الوصول', 'Arrival time');
  String get trackingStatApprox => _('تقريبًا للوصول', 'until arrival');
  String get trackingStatDuration => _('مدة التوصيل', 'Delivery time');
  String minutesShort(int n) => _('$n د', '$n min');
  String minutesRange(int a, int b) => _('$a–$b د', '$a–$b min');
  /// The third step as the design words it ("تم التوصيل"), distinct from the
  /// list badge's "تم الإيصال".
  String get trackingStepDelivered => _('تم التوصيل', 'Delivered');
  String get driverRole => _('مندوب التوصيل', 'Delivery driver');
  String get callDriver => _('اتصال بالمندوب', 'Call the driver');
  String get messageDriver => _('مراسلة المندوب', 'Message the driver');
  String get codTitle => _('الدفع عند الاستلام', 'Cash on delivery');
  String get codSubtitle => _('لا دفع إلكتروني — ادفع نقدًا عند الاستلام', 'No online payment — pay cash on delivery');
  String get codTipPreparing => _('لا حاجة لأي دفع الآن، سنذكّرك عند خروج طلبك للتوصيل', 'Nothing to pay now; we will remind you when it is on the way');
  String codTipOnTheWay(String amount) => _('جهّز $amount ر.س نقدًا — المندوب يحمل فكّة حتى 100 ر.س', 'Have SAR $amount in cash — the driver carries change up to SAR 100');
  String get paidCashTitle => _('تم الدفع نقدًا', 'Paid in cash');
  String paidCashSubtitle(String time) => _('استلم المندوب المبلغ · $time', 'The driver collected the amount · $time');
  String get deliverToLabel => _('التوصيل إلى', 'Deliver to');
  String subtotalWithCount(int n) => _('المجموع الفرعي ($n منتج)', 'Subtotal ($n items)');
  String get paymentMethodLabel => _('طريقة الدفع', 'Payment method');
  String paymentMethodShort(String method) => switch (method) {
        'cash_on_delivery' => _('نقدًا عند الاستلام', 'Cash on delivery'),
        'online' => _('دفع إلكتروني', 'Online'),
        _ => _('الدفع في المتجر', 'Pay at the store'),
      };

  // Automatic location on launch
  String get locationConfirmTitle => _('هل هذا موقعك؟', 'Is this your location?');
  String get locationConfirmHint => _('حددنا موقعك تلقائياً لنعرض لك رسوم التوصيل والمتاجر القريبة بدقة. أكّده أو غيّره.', 'We detected your location to show accurate delivery fees and nearby stores. Confirm it or change it.');
  String get locationConfirmButton => _('نعم، هذا موقعي', 'Yes, this is my location');
  String get locationChangeButton => _('تغيير الموقع', 'Change location');
  String get locationUpdateTitle => _('يبدو أنك في موقع مختلف', 'You seem to be somewhere else');
  String get locationUpdateHint => _('هل تريد تحديث موقعك المحفوظ إلى موقعك الحالي؟', 'Update your saved location to where you are now?');
  String get locationUpdateButton => _('تحديث إلى الموقع الحالي', 'Update to current location');
  String get locationKeepButton => _('إبقاء المحفوظ', 'Keep saved');
  String get locationDetected => _('موقعك الحالي', 'Your current location');
  String get locationSavedCaption => _('الموقع المحفوظ', 'Saved location');

  // Status (spec §19)
  String status(String value) => switch (value) {
        'pending' => _('بالانتظار', 'Pending'),
        'confirmed' => _('مؤكد', 'Confirmed'),
        'checked_in' => _('حضر', 'Checked in'),
        'completed' => _('مكتمل', 'Completed'),
        'cancelled' => _('ملغى', 'Cancelled'),
        'no_show' => _('لم يحضر', 'No-show'),
        _ => value,
      };
}
