# شجرة ملفات الكود — Azir / easy app

آخر تحديث: 2026-12-03. المستودع monorepo واحد:

```
all-in/
├── Back-end/      Laravel 13 (PHP 8.5) — الـ API لكل التطبيقات
├── frond-end/     React 19 + Vite + TypeScript — بوابة التاجر (portal.azir.sa)
├── flutter/       تطبيق العملاء (sa.azir.app) — Flutter / Riverpod / go_router
├── driver/        تطبيق السائقين (sa.azir.driver) — Flutter
├── landing/       صفحات الهبوط الثابتة (index / merchants / promo)
├── deploy/        bootstrap.sh + nginx/*.conf + systemd/azir-queue.service + DEPLOY.md
├── design/        ملفات التصميم
└── docs/          هذا الملف + عقود الـ API
```

---

## 1) Back-end (Laravel)

```
Back-end/
├── app/
│   ├── Console/Commands/
│   │   ├── CatalogTaxonomyCommand      catalog:taxonomy — الأقسام الـ13 والصور
│   │   ├── ImportCatalog               catalog:import — استيراد مكتبة المنتجات
│   │   ├── MenuSearchIndexCommand      menu:search-index — فهرس القائمة الذكية
│   │   ├── ResolveBranchPins           إحداثيات الفروع
│   │   └── SendAppointmentReminders    تذكير المواعيد
│   │
│   ├── Domain/                         منطق الأعمال (بلا HTTP)
│   │   ├── Audit/        AuditLogger
│   │   ├── Booking/      BookingService, BookingStatus, Events/, Exceptions/
│   │   ├── Catalog/      CatalogTaxonomy
│   │   ├── Concerns/     BelongsToTenant   ← عزل المستأجرين
│   │   ├── Discovery/    StoreResolver, QrCodeService
│   │   ├── Identity/     OtpService, Sms/{SmsSender, LogSmsSender}
│   │   ├── Merchant/     MerchantOnboardingService, OpeningHoursSummary
│   │   ├── Notification/ NotificationDispatcher, NotificationChannel,
│   │   │                 Channels/{FcmPushChannel, InAppChannel, LogPushChannel},
│   │   │                 Fcm/{FcmClient, FcmResult}
│   │   ├── Ordering/     OrderService, OrderStatus, DeliveryPricing, Events/, Exceptions/
│   │   ├── Scheduling/   AvailabilityEngine, AvailabilityCache, Slot, StaffAssigner
│   │   └── SmartList/    OpenAiListInterpreter, HeuristicListParser,
│   │                     ShoppingListMatcher, ArabicText, RequestedItem,
│   │                     InterpretedList, InterpretationFailed
│   │
│   ├── Engines/                        نوع النشاط يحدد القواعد
│   │   ├── BusinessEngine, BusinessEngineRegistry
│   │   ├── Restaurant/RestaurantEngine
│   │   ├── Supermarket/SupermarketEngine   (storefrontCatalog, COD, الحالات)
│   │   └── BeautyWellness/BeautyWellnessEngine
│   │
│   ├── Http/
│   │   ├── Controllers/Api/V1/
│   │   │   ├── Auth/       OtpController, MerchantAuthController, DriverAuthController
│   │   │   ├── PublicApi/  StoreController, StoreItemsController, AvailabilityController,
│   │   │   │               SmartListController, DeepLinkController
│   │   │   ├── Customer/   OrderController, BookingController, AddressController,
│   │   │   │               CarController, DeliveryQuoteController, DeviceTokenController,
│   │   │   │               MyStoresController, NotificationController, ProfileController
│   │   │   ├── Merchant/   DashboardController, GroceryDashboardController, OrderController,
│   │   │   │               BookingController, MenuCategoryController, MenuItemController,
│   │   │   │               CatalogLibraryController, BranchController, StaffController,
│   │   │   │               ServiceController, ServiceCategoryController, TimeOffController,
│   │   │   │               DriverController, PopupController, QrController, MediaController,
│   │   │   │               SettingsController, OnboardingController, MerchantController,
│   │   │   │               CustomerController
│   │   │   ├── Driver/     DriverOrderController
│   │   │   └── Admin/      MerchantController, MetricsController
│   │   ├── Middleware/     ResolveTenant, EnsureRole, EnsureMerchantApproved, SetLocale
│   │   ├── Requests/Auth/  OtpRequestRequest, OtpVerifyRequest, MerchantLoginRequest
│   │   └── Resources/      StorefrontResource, MenuCategoryResource, MenuItemResource,
│   │                       MenuOptionGroupResource, OrderResource, OrderItemResource,
│   │                       OrderTrackingResource, BookingResource, BranchResource,
│   │                       StaffResource, ServiceResource, ServiceCategoryResource,
│   │                       DriverResource, StorePopupResource, CatalogProductResource,
│   │                       CustomerAddressResource, CustomerCarResource, UserResource
│   │
│   ├── Models/                         38 نموذج
│   │   Merchant, MerchantSetting, Store, Branch, BranchSchedule, StorePopup, QrCode, QrScan
│   │   User, Customer, CustomerAddress, CustomerCar, CustomerStore, DeviceToken, OtpCode
│   │   MenuCategory, MenuItem, MenuOptionGroup, MenuOption, CatalogCategory, CatalogProduct
│   │   Order, OrderItem, OrderItemOption, Payment, Driver
│   │   Booking, BookingSettings, BookingStatusHistory, Service, ServiceCategory,
│   │   Staff, StaffSchedule, TimeOff
│   │   WaslaNotification, AuditLog, AiUsageLog, DeepLinkAttribution
│   │
│   ├── Policies/      TenantOwnedPolicy + سياسة لكل نموذج (Order, Booking, Store, Staff …)
│   ├── Observers/     BookingAvailabilityObserver, ScheduleAvailabilityObserver
│   ├── Listeners/     SendOrderNotification, SendBookingNotification
│   ├── Providers/     AppServiceProvider
│   └── Support/       TenantContext, PhoneNumber, TokenGenerator, ZatcaQr,
│                      ImageOptimizer, MapsLink, TimeRange
│
├── routes/            api.php (كل الـ API)، web.php، console.php
├── config/            wasla.php (المحركات والإعدادات) + ملفات لارافل القياسية
├── database/
│   ├── migrations/    56 ملف
│   ├── seeders/       DatabaseSeeder, AzirRestaurantSeeder, SupermarketSeeder,
│   │                  AstrofRoasterySeeder, DemoSeeder + assets/{azir,astrof,catalog}
│   ├── factories/
│   └── data/          catalog-sample.csv
├── lang/{ar,en}/      رسائل الأخطاء والإشعارات
├── scripts/           catalog_xlsx_to_csv.py
├── tests/
│   ├── Feature/       ~33 ملف (Order, Booking, SmartList, StoreItems, Supermarket, Driver …)
│   ├── Unit/          SmartListParsingTest, PhoneNumberTest, MapsLinkTest
│   └── Concurrency/   attempt_booking
├── public/  resources/  bootstrap/  storage/ (مُتجاهَل)
└── .env.production.example
```

**تدفق الطلب:** `routes/api.php` → Middleware (ResolveTenant/EnsureRole) → Controller →
Domain Service (OrderService / BookingService …) ← Engine (قواعد النشاط) → Model → Resource (JSON).

---

## 2) frond-end (بوابة التاجر — React)

```
frond-end/
├── src/
│   ├── main.tsx, App.tsx, index.css
│   ├── app/
│   │   ├── router.tsx      كل المسارات
│   │   ├── AppShell.tsx    الهيكل + القائمة الجانبية (خضراء للسوبرماركت)
│   │   ├── auth.tsx        جلسة التاجر
│   │   └── i18n.tsx        عربي/إنجليزي
│   ├── api/
│   │   ├── client.ts       fetch + VITE_API_BASE + mediaUrl()
│   │   └── types.ts        أنواع الـ API
│   ├── components/
│   │   ├── ui/             Button, Card, Input, Toggle, StatusBadge
│   │   └── shared/         Modal, PageHeader, EmptyState, WeeklyHours
│   ├── features/
│   │   ├── auth/           LoginPage, RegisterPage
│   │   ├── onboarding/
│   │   ├── dashboard/      DashboardPage
│   │   ├── orders/         OrdersPage, TrackingMap
│   │   ├── bookings/       BookingsPage
│   │   ├── menu/           MenuPage, OptionGroupsEditor, useStoreType
│   │   ├── grocery/        GroceryDashboardPage, GroceryOrdersPage (لوحة 4 أعمدة),
│   │   │                   CatalogPage, LibraryPage (مكتبة المنتجات), groceryOrders, categoryGlyph
│   │   ├── services/       ServicesPage
│   │   ├── staff/          StaffPage, TimeOffModal
│   │   ├── branches/       BranchesPage, BranchForm
│   │   ├── drivers/        DriversPage
│   │   ├── customers/      CustomersPage
│   │   ├── popups/         PopupsPage (إعلانات الدخول)
│   │   ├── qr/             QrPage
│   │   └── settings/       SettingsPage, DeliveryPricingCard, StoreMediaPanel
│   ├── admin/              AdminShell, AdminMerchantsPage, AdminMetricsPage
│   ├── lib/                cn.ts, mapsLink.ts
│   └── locales/            ar.ts, en.ts, index.ts
├── .env.production         VITE_API_BASE / VITE_MEDIA_BASE → api.azir.sa
└── vite.config.ts, package.json
```

---

## 3) flutter (تطبيق العملاء)

```
flutter/lib/
├── main.dart                ProviderScope + الإشعارات + انتهاء الجلسة
├── core/
│   ├── config/              env.dart (WASLA_API_BASE)، server_dialog.dart
│   ├── network/             api_client.dart (Dio + التوكن + 401)
│   ├── router/              app_router.dart، transitions.dart
│   ├── push/                push_service.dart (FCM)
│   ├── localization/        strings.dart (كل النصوص عربي/إنجليزي)
│   ├── location/            device_location، geocode، saved_location، location_onboarding
│   ├── storage/             token_store.dart
│   ├── theme/               app_theme.dart (Ds — نظام المطاعم)
│   ├── widgets/             app_image، skeleton، top_banner، offline_banner، riyal_price …
│   └── connectivity، foreground_poll، haptics، session_cache
├── features/
│   ├── auth/                auth_repository، phone_screen (OTP)
│   ├── home/                home_screen، store_card، my_stores_repository
│   ├── qr_scanner/          scanner_screen، store_token_parser
│   ├── stores/
│   │   ├── data/            store_repository، product_feed (التصفح المقسّم)
│   │   ├── domain/          storefront، menu، map_targets
│   │   └── presentation/    storefront_header، store_popup، store_avatar …
│   ├── menu/                (المطاعم + المشترك) cart_controller، cart_screen، item_sheet،
│   │                        order_repository، orders_screen، order_status_screen،
│   │                        invoice_screen، addresses، cars، map_picker، delivery_* …
│   ├── grocery/             (السوبرماركت — نظام Gr) grocery_storefront، grocery_theme،
│   │                        grocery_widgets، grocery_product_card، grocery_product_sheet،
│   │                        grocery_reorder، grocery_categories_screen، grocery_category_screen،
│   │                        grocery_search_screen، grocery_order_tracking_screen،
│   │                        grocery_nav_bar، smart_list_screen، smart_list_repository
│   └── booking/             booking_flow، booking_flow_screen، steps/ (الصالونات)
└── test/                    ~25 ملف اختبار
```

## 4) driver (تطبيق السائقين)

```
driver/lib/
├── core/        api_client، env، push_service، router، strings، theme، token_store، widgets
└── features/
    ├── auth/      login_screen، session
    ├── orders/    board_screen، order_detail_screen، order_model، order_repository
    ├── location/  location_heartbeat (الموقع الحي)
    └── profile/   profile_screen
```
