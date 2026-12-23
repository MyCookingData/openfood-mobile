import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openfood_models/openfood_models.dart';
import 'package:openfood_mobile/main.dart';
import 'package:openfood_mobile/providers/cart_provider.dart';
import 'package:openfood_mobile/services/auth_service.dart';
import 'package:openfood_mobile/services/database_service.dart';
import 'package:openfood_mobile/services/notification_service.dart';
import 'package:openfood_mobile/services/order_notification_service.dart';
import 'package:openfood_mobile/utils/app_clock_notifier.dart';
import 'package:openfood_mobile/utils/cached_tile_provider.dart';
import 'package:openfood_mobile/utils/carousel_action_handler.dart';
import 'package:openfood_mobile/utils/opening_hours_helper.dart' as mobile_hours;
import 'package:openfood_mobile/utils/restaurant_helper.dart';
import 'package:openfood_mobile/screens/legal/legal_viewer_screen.dart';
import 'package:openfood_mobile/screens/referral_screen.dart';
import 'package:openfood_mobile/services/referral_service.dart';
import 'package:openfood_mobile/widgets/banner_card.dart';
import 'package:openfood_mobile/widgets/bestseller_card.dart';
import 'package:openfood_mobile/widgets/dish_card.dart';
import 'package:openfood_mobile/widgets/product_tile.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('OpeningHoursHelper Tests', () {
    test('defaultOpeningHours structure', () {
      final hours = OpeningHoursHelper.defaultOpeningHours();
      expect(hours.containsKey('monday'), isTrue);
      expect(hours.containsKey('sunday'), isTrue);
      expect(hours['monday']!['isOpen'], isTrue);
      expect(hours['sunday']!['isOpen'], isFalse);
    });

    test('parseMinutes works properly', () {
      expect(OpeningHoursHelper.parseMinutes('11:30'), 11 * 60 + 30);
      expect(OpeningHoursHelper.parseMinutes('11h30'), 11 * 60 + 30);
      expect(OpeningHoursHelper.parseMinutes('00:00'), 0);
      expect(OpeningHoursHelper.parseMinutes(null), isNull);
    });

    test('formatTimeDisplay formats properly', () {
      expect(OpeningHoursHelper.formatTimeDisplay('11:30'), '11h30');
      expect(OpeningHoursHelper.formatTimeDisplay('9:05'), '09h05');
      expect(OpeningHoursHelper.formatTimeDisplay('18h00'), '18h00');
    });

    test('getStatus returns open during open slot', () {
      final hours = {
        'monday': const DaySchedule(isOpen: true, open: '11:30', close: '14:30', hasSecondSlot: true, open2: '18:30', close2: '22:30').toJson(),
      };
      // Monday at 12:15
      final dt = DateTime(2026, 11, 16, 12, 15); // Nov 16, 2026 is Monday
      final status = OpeningHoursHelper.getStatus(hours, now: dt);
      expect(status.isOpen, isTrue);
      expect(status.detailStatus, contains('ferme à 14h30'));
    });

    test('getStatus returns closed between lunch and dinner slot', () {
      final hours = {
        'monday': const DaySchedule(isOpen: true, open: '11:30', close: '14:30', hasSecondSlot: true, open2: '18:30', close2: '22:30').toJson(),
      };
      // Monday at 16:00
      final dt = DateTime(2026, 11, 16, 16, 00);
      final status = OpeningHoursHelper.getStatus(hours, now: dt);
      expect(status.isOpen, isFalse);
      expect(status.detailStatus, contains('ouvre à 18h30'));
    });

    test('getStatus respects manual inactif override', () {
      final hours = {
        'monday': const DaySchedule(isOpen: true, open: '11:30', close: '14:30', hasSecondSlot: false).toJson(),
      };
      final dt = DateTime(2026, 11, 16, 12, 15);
      final status = OpeningHoursHelper.getStatus(hours, manualStatus: 'inactif', now: dt);
      expect(status.isOpen, isFalse);
      expect(status.detailStatus, contains('Fermé'));
    });
  });

  group('Restaurant startingPrice Tests', () {
    test('RestaurantModel correctly deserializes numeric startingPrice', () {
      final json = {
        'id': 'resto_1',
        'name': 'Test Resto',
        'imageUrl': '',
        'startingPrice': 8.5,
      };
      final resto = RestaurantModel.fromJson(json);
      expect(resto.startingPrice, 8.5);
    });

    test('RestaurantModel correctly deserializes string startingPrice', () {
      final json = {
        'id': 'resto_2',
        'name': 'Test Resto 2',
        'imageUrl': '',
        'startingPrice': '12,50 €',
      };
      final resto = RestaurantModel.fromJson(json);
      expect(resto.startingPrice, 12.5);
    });

    test('RestaurantModel correctly serializes startingPrice', () {
      final resto = RestaurantModel(
        id: 'resto_3',
        name: 'Test Resto 3',
        imageUrl: '',
        startingPrice: 9.0,
      );
      final json = resto.toJson();
      expect(json['startingPrice'], 9.0);
    });
  });

  group('AuthService.formatPhoneNumber Tests', () {
    test('normalizes Martinique, Guadeloupe, Guyane, and France numbers', () {
      expect(AuthService.formatPhoneNumber('0696 12 34 56'), '+596696123456');
      expect(AuthService.formatPhoneNumber('+596 0696 12 34 56'), '+596696123456');
      expect(AuthService.formatPhoneNumber('0690 11 22 33'), '+590690112233');
      expect(AuthService.formatPhoneNumber('0694 44 55 66'), '+594694445566');
      expect(AuthService.formatPhoneNumber('06 12 34 56 78'), '+33612345678');
    });
  });

  group('RestaurantHelper.closedOrderMessage Tests', () {
    test('formats message with nextChangeText when present', () {
      const status = RestaurantOpenStatus(
        isOpen: false,
        shortStatus: 'Fermé',
        detailStatus: 'Fermé · ouvre à 18h30',
        nextChangeText: 'ouvre à 18h30',
      );
      final msg = RestaurantHelper.closedOrderMessage('QG StreetFood', status);
      expect(msg, 'QG StreetFood est actuellement fermé (ouvre à 18h30). Impossible de commander pour le moment.');
    });

    test('formats message cleanly when nextChangeText is empty or name is empty', () {
      const status = RestaurantOpenStatus(
        isOpen: false,
        shortStatus: 'Fermé',
        detailStatus: 'Fermé',
      );
      final msg = RestaurantHelper.closedOrderMessage('', status);
      expect(msg, 'Ce restaurant est actuellement fermé. Impossible de commander pour le moment.');
    });
  });

  group('MenuOrderHelper & Ordering Models Tests', () {
    test('sortCategories prioritizes restaurant order, then global order, then alphabetical', () {
      final result = MenuOrderHelper.sortCategories(
        ['Zebra', 'Burgers & wraps', 'Poulet à partager', 'Soft & boissons', 'Alpha', 'Poulet'],
        restaurantCategoryOrder: ['Soft & boissons', 'burgers & wraps '],
        globalCategoryOrder: {'Poulet': 2, 'Poulet à partager': 21},
      );

      expect(result, [
        'Soft & boissons',
        'Burgers & wraps',
        'Poulet',
        'Poulet à partager',
        'Alpha',
        'Zebra',
      ]);
    });

    test('sortProductModels puts ordered items first, then legacy null sortOrder alphabetically by name then id', () {
      final products = [
        ProductModel(id: 'p_legacy_b', restaurantId: 'r1', category: 'Burgers', name: 'Burger B', description: '', image: '', priceHT: 10),
        ProductModel(id: 'p_2', restaurantId: 'r1', category: 'Burgers', name: 'Alpha', description: '', image: '', priceHT: 10, sortOrder: 1),
        ProductModel(id: 'p_legacy_a2', restaurantId: 'r1', category: 'Burgers', name: 'Burger A', description: '', image: '', priceHT: 10),
        ProductModel(id: 'p_1', restaurantId: 'r1', category: 'Burgers', name: 'Zeta', description: '', image: '', priceHT: 10, sortOrder: 0),
        ProductModel(id: 'p_legacy_a1', restaurantId: 'r1', category: 'Burgers', name: 'Burger A', description: '', image: '', priceHT: 10),
      ];

      final sorted = MenuOrderHelper.sortProductModels(products);
      expect(sorted.map((p) => p.id).toList(), [
        'p_1',
        'p_2',
        'p_legacy_a1',
        'p_legacy_a2',
        'p_legacy_b',
      ]);
    });

    test('nextSortOrderForCategory computes 0, max+1, or null for legacy categories', () {
      expect(MenuOrderHelper.nextSortOrderForCategory(const []), 0);

      final ordered = [
        ProductModel(id: 'a', restaurantId: 'r1', category: 'C', name: 'A', description: '', image: '', priceHT: 5, sortOrder: 0),
        ProductModel(id: 'b', restaurantId: 'r1', category: 'C', name: 'B', description: '', image: '', priceHT: 5, sortOrder: 3),
      ];
      expect(MenuOrderHelper.nextSortOrderForCategory(ordered), 4);

      final mixedLegacy = [
        ProductModel(id: 'a', restaurantId: 'r1', category: 'C', name: 'A', description: '', image: '', priceHT: 5, sortOrder: 0),
        ProductModel(id: 'b', restaurantId: 'r1', category: 'C', name: 'B', description: '', image: '', priceHT: 5),
      ];
      expect(MenuOrderHelper.nextSortOrderForCategory(mixedLegacy), isNull);
    });

    test('ProductModel serializes sortOrder and falls back to legacy order key', () {
      final fromSortOrder = ProductModel.fromJson({
        'id': 'p1',
        'restaurantId': 'r1',
        'category': 'Burgers',
        'name': 'Classic',
        'priceHT': 8.0,
        'sortOrder': 2,
      });
      expect(fromSortOrder.sortOrder, 2);
      expect(fromSortOrder.toJson()['sortOrder'], 2);

      final fromLegacyOrder = ProductModel.fromJson({
        'id': 'p2',
        'restaurantId': 'r1',
        'category': 'Burgers',
        'name': 'Legacy',
        'priceHT': 9.0,
        'order': 4.0,
      });
      expect(fromLegacyOrder.sortOrder, 4);

      final withoutOrder = ProductModel.fromJson({
        'id': 'p3',
        'restaurantId': 'r1',
        'category': 'Burgers',
        'name': 'NoOrder',
        'priceHT': 7.0,
      });
      expect(withoutOrder.sortOrder, isNull);
      expect(withoutOrder.toJson().containsKey('sortOrder'), isFalse);
    });

    test('RestaurantModel round-trips categoryOrder and defaults to empty list', () {
      final withOrder = RestaurantModel.fromJson({
        'id': 'r1',
        'name': 'Resto 1',
        'imageUrl': '',
        'categoryOrder': ['Burgers', ' Desserts ', '', null],
      });
      expect(withOrder.categoryOrder, ['Burgers', 'Desserts']);
      expect(withOrder.toJson()['categoryOrder'], ['Burgers', 'Desserts']);

      final withoutOrder = RestaurantModel.fromJson({
        'id': 'r2',
        'name': 'Resto 2',
        'imageUrl': '',
      });
      expect(withoutOrder.categoryOrder, isEmpty);
      expect(withoutOrder.toJson()['categoryOrder'], isEmpty);
    });
  });

  group('DriverPayoutHelper & OrderModel Payout Tests', () {
    OrderModel makeOrder({
      required String id,
      String? driverId = 'drv_1',
      String? driverName = 'Jean Livreur',
      int status = 3,
      double totalAmount = 25.0,
      double? deliveryFee,
      double? driverPayout,
      bool driverPaid = false,
      DateTime? createdAt,
      DateTime? deliveredAt,
      DateTime? driverPaidAt,
    }) {
      return OrderModel(
        id: id,
        userId: 'cust_1',
        restaurantId: 'resto_1',
        restaurantName: 'Le Grill',
        status: status,
        totalAmount: totalAmount,
        deliveryFee: deliveryFee,
        items: const [],
        createdAt: createdAt ?? DateTime(2026, 11, 20, 12, 0),
        deliveredAt: deliveredAt,
        driverId: driverId,
        driverName: driverName,
        driverPayout: driverPayout,
        driverPaid: driverPaid,
        driverPaidAt: driverPaidAt,
      );
    }

    test('calculatePayout returns 100% of deliveryFee or 2.50 fallback for legacy null orders', () {
      expect(DriverPayoutHelper.calculatePayout(3.50), 3.50);
      expect(DriverPayoutHelper.calculatePayout(4.246), 4.25);
      expect(DriverPayoutHelper.calculatePayout(0.0), 0.00);
      expect(DriverPayoutHelper.calculatePayout(null), 2.50);
    });

    test('resolveOrderPayout respects driverPayout override, else 100% deliveryFee, else 2.50 legacy fallback', () {
      final withFee = makeOrder(id: 'o1', totalAmount: 30.0, deliveryFee: 4.10);
      final overridden = makeOrder(id: 'o2', totalAmount: 30.0, deliveryFee: 4.10, driverPayout: 8.75);
      final legacy = makeOrder(id: 'o3', totalAmount: 30.0, deliveryFee: null);
      expect(DriverPayoutHelper.resolveOrderPayout(withFee), 4.10);
      expect(DriverPayoutHelper.resolveOrderPayout(overridden), 8.75);
      expect(DriverPayoutHelper.resolveOrderPayout(legacy), 2.50);
    });

    test('buildDriverSummaries aggregates delivered, in-progress, paid/unpaid and excludes cancelled/unassigned', () {
      final orders = [
        makeOrder(id: 'o1', driverId: 'd1', totalAmount: 20.0, deliveryFee: 3.50, driverPaid: true), // 3.50 paid
        makeOrder(id: 'o2', driverId: 'd1', totalAmount: 30.0, deliveryFee: 4.20, driverPaid: false), // 4.20 unpaid
        makeOrder(id: 'o3', driverId: 'd1', status: 2, totalAmount: 40.0, deliveryFee: 5.00), // in progress
        makeOrder(id: 'o4', driverId: 'd1', status: 4, totalAmount: 50.0, deliveryFee: 5.00), // cancelled
        makeOrder(id: 'o5', driverId: null, status: 3, totalAmount: 15.0, deliveryFee: 2.50), // unassigned
        makeOrder(id: 'o6', driverId: 'd2', driverName: null, totalAmount: 10.0, deliveryFee: 2.50, driverPayout: 6.00), // 6.00 unpaid
      ];

      final summaries = DriverPayoutHelper.buildDriverSummaries(
        orders,
        driverProfiles: {
          'd2': {'name': 'Marc Vélo', 'phone': '0696112233', 'vehicleType': 'Vélo'},
        },
      );

      expect(summaries.length, 2);
      // Sorted by unpaidAmount desc: d2 has 6.00 unpaid, d1 has 4.20 unpaid
      expect(summaries[0].driverId, 'd2');
      expect(summaries[0].driverName, 'Marc Vélo');
      expect(summaries[0].vehicleType, 'Vélo');
      expect(summaries[0].unpaidAmount, 6.00);
      expect(summaries[0].deliveredOrdersCount, 1);

      expect(summaries[1].driverId, 'd1');
      expect(summaries[1].deliveredOrdersCount, 2);
      expect(summaries[1].inProgressOrdersCount, 1);
      expect(summaries[1].totalOrderVolume, 50.0);
      expect(summaries[1].totalAmountDue, 7.70);
      expect(summaries[1].paidAmount, 3.50);
      expect(summaries[1].unpaidAmount, 4.20);
      expect(summaries[1].unpaidOrdersCount, 1);
    });

    test('buildPeriodSummaries groups properly by day, week (ISO Mon-Sun), and month', () {
      final orders = [
        makeOrder(id: 'o1', driverId: 'd1', totalAmount: 20.0, deliveryFee: 3.50, deliveredAt: DateTime(2026, 11, 23, 12, 0), driverPaid: true), // Mon W48, 3.50 paid
        makeOrder(id: 'o2', driverId: 'd2', totalAmount: 30.0, deliveryFee: 4.20, deliveredAt: DateTime(2026, 11, 25, 19, 0)), // Wed W48, 4.20 unpaid
        makeOrder(id: 'o3', driverId: 'd1', totalAmount: 10.0, deliveryFee: 2.50, deliveredAt: DateTime(2026, 10, 15, 13, 0)), // Oct W42, 2.50 unpaid
      ];

      final days = DriverPayoutHelper.buildPeriodSummaries(orders, granularity: PayoutPeriodGranularity.day);
      expect(days.length, 3);
      expect(days.first.periodLabel, '25/11/2026');
      expect(days.first.totalAmountDue, 4.20);

      final weeks = DriverPayoutHelper.buildPeriodSummaries(orders, granularity: PayoutPeriodGranularity.week);
      expect(weeks.length, 2);
      expect(weeks[0].deliveredOrdersCount, 2);
      expect(weeks[0].activeDriversCount, 2);
      expect(weeks[0].totalAmountDue, 7.70);
      expect(weeks[0].paidAmount, 3.50);
      expect(weeks[0].unpaidAmount, 4.20);

      final months = DriverPayoutHelper.buildPeriodSummaries(orders, granularity: PayoutPeriodGranularity.month);
      expect(months.length, 2);
      expect(months[0].periodLabel, 'Novembre 2026');
      expect(months[0].totalAmountDue, 7.70);
      expect(months[1].periodLabel, 'Octobre 2026');
      expect(months[1].totalAmountDue, 2.50);
    });

    test('CSV exports include UTF-8 BOM, semicolon separator, decimal comma, and quoting', () {
      final order = OrderModel(
        id: 'order123456',
        userId: 'u1',
        restaurantId: 'r1',
        restaurantName: 'Le "Grill"; Créole',
        status: 3,
        totalAmount: 25.0,
        deliveryFee: 3.50,
        items: const [],
        createdAt: DateTime(2026, 11, 27, 14, 5),
        deliveredAt: DateTime(2026, 11, 27, 14, 30),
        driverId: 'd1',
        driverName: 'Paul',
        driverPaid: false,
      );

      final summaries = DriverPayoutHelper.buildDriverSummaries([order]);
      final summaryCsv = DriverPayoutHelper.generateDriversSummaryCsv(summaries);
      expect(summaryCsv.startsWith('\uFEFF'), isTrue);
      expect(summaryCsv, contains('Paul;;;1;0;25,00;3,50;0,00;3,50;3,50'));

      final ordersCsv = DriverPayoutHelper.generateOrdersCsv([order]);
      expect(ordersCsv.startsWith('\uFEFF'), isTrue);
      expect(ordersCsv, contains('27/11/2026;14:30;#ORDER123;Paul;"Le ""Grill""; Créole";25,00;3,50;À payer;'));
    });

    test('Stripe Connect models and validation helpers', () {
      expect(DriverPayoutHelper.isValidStripeAccountId('acct_1N2abcXYZ'), isTrue);
      expect(DriverPayoutHelper.isValidStripeAccountId('  acct_1Q90ab  '), isTrue);
      expect(DriverPayoutHelper.isValidStripeAccountId(''), isFalse);
      expect(DriverPayoutHelper.isValidStripeAccountId(null), isFalse);
      expect(DriverPayoutHelper.isValidStripeAccountId('cus_123456'), isFalse);
      expect(DriverPayoutHelper.isValidStripeAccountId('acct_'), isFalse);
      expect(DriverPayoutHelper.isValidStripeAccountId('acct_123 456'), isFalse);

      final user = UserModel.fromJson({
        'id': 'u_drv_1',
        'email': 'driver@openfood.fr',
        'name': 'Alex',
        'role': 'livreur',
        'stripeAccountId': 'acct_1DriverXYZ',
        'createdAt': '2026-11-27T12:00:00.000Z',
      });
      expect(user.stripeAccountId, 'acct_1DriverXYZ');
      expect(user.toJson()['stripeAccountId'], 'acct_1DriverXYZ');

      final order = OrderModel(
        id: 'ord_stripe_1',
        userId: 'u_cust_1',
        restaurantId: 'r_1',
        restaurantName: 'Chez Léo',
        status: 3,
        totalAmount: 29.0,
        items: const [],
        createdAt: DateTime(2026, 11, 27, 12, 0),
        deliveredAt: DateTime(2026, 11, 27, 12, 30),
        driverId: 'u_drv_1',
        subtotalAmount: 25.0,
        deliveryFee: 2.75,
        managementFee: 1.25,
        smallOrderFee: 0.0,
        restaurantAmount: 19.50,
        restaurantStripeAccountId: 'acct_1RestoABC',
        driverStripeTransferId: 'tr_123456',
      );
      final mapped = order.toMap();
      expect(mapped['subtotalAmount'], 25.0);
      expect(mapped['deliveryFee'], 2.75);
      expect(mapped['managementFee'], 1.25);
      expect(mapped['smallOrderFee'], 0.0);
      expect(mapped['restaurantAmount'], 19.50);
      expect(mapped['restaurantStripeAccountId'], 'acct_1RestoABC');
      expect(mapped['driverStripeTransferId'], 'tr_123456');

      final summaries = DriverPayoutHelper.buildDriverSummaries(
        [order],
        driverProfiles: {
          'u_drv_1': {
            'name': 'Alex',
            'stripeAccountId': 'acct_1DriverXYZ',
          },
        },
      );
      expect(summaries.length, 1);
      expect(summaries.first.stripeAccountId, 'acct_1DriverXYZ');
    });
  });

  group('RestaurantFeeShareHelper & Rules Tests', () {
    test('default OpenFood rule splits basket 78% restaurant / 22% OpenFood, 100% service to OpenFood, 100% delivery to driver', () {
      const rule = RestaurantFeeShareRule();
      final res = RestaurantFeeShareHelper.calculateBreakdown(
        totalAmount: 29.75,
        foodAmount: 25.00,
        deliveryFee: 3.50,
        rule: rule,
      );
      expect(res.estimatedStripeFee, 0.70);
      expect(res.restaurantStripeFee, 0.0);
      expect(res.commissionAmount, 5.50);
      expect(res.restaurantTransferAmount, 19.50);
      expect(res.serviceFees, 1.25);
      expect(res.driverDeliveryShare, 3.50);
      expect(res.openFoodNetShare, 6.75);
      expect(res.platformShareAmount, 10.25);
      expect(res.restaurantTransferAmount + res.driverDeliveryShare + res.openFoodNetShare, 29.75);

      final smallOrder = RestaurantFeeShareHelper.calculateBreakdown(
        totalAmount: 15.00,
        foodAmount: 10.00,
        deliveryFee: 2.50,
        rule: rule,
      );
      expect(smallOrder.commissionAmount, 2.20);
      expect(smallOrder.restaurantTransferAmount, 7.80);
      expect(smallOrder.serviceFees, 2.50);
      expect(smallOrder.driverDeliveryShare, 2.50);
      expect(smallOrder.openFoodNetShare, 4.70);
      expect(smallOrder.platformShareAmount, 7.20);

      final clickCollect = RestaurantFeeShareHelper.calculateBreakdown(
        totalAmount: 21.00,
        foodAmount: 20.00,
        deliveryFee: 0.00,
        rule: rule,
      );
      expect(clickCollect.commissionAmount, 4.40);
      expect(clickCollect.restaurantTransferAmount, 15.60);
      expect(clickCollect.serviceFees, 1.00);
      expect(clickCollect.driverDeliveryShare, 0.00);
      expect(clickCollect.openFoodNetShare, 5.40);
      expect(clickCollect.platformShareAmount, 5.40);

      final desc = RestaurantFeeShareHelper.describeRuleFr(rule);
      expect(desc, contains('78 % Restaurateur'));
      expect(desc, contains('22 % OpenFood'));
      expect(desc, contains('Frais de service : 100 % OpenFood'));
      expect(desc, contains('Livraison : 100 % Livreur'));
    });

    test('explicit food_only keeps 100% food for restaurant and service/delivery on platform', () {
      const rule = RestaurantFeeShareRule(feeShareMode: FeeShareModes.foodOnly);
      final res = RestaurantFeeShareHelper.calculateBreakdown(
        totalAmount: 29.75,
        foodAmount: 25.00,
        deliveryFee: 3.50,
        rule: rule,
      );
      expect(res.commissionAmount, 0.0);
      expect(res.restaurantTransferAmount, 25.00);
      expect(res.serviceFees, 1.25);
      expect(res.driverDeliveryShare, 3.50);
      expect(res.openFoodNetShare, 1.25);
      expect(res.platformShareAmount, 4.75);
    });

    test('custom commission mode deducts percentage + fixed commission accurately', () {
      const rule = RestaurantFeeShareRule(
        feeShareMode: FeeShareModes.commission,
        platformCommissionPercent: 10.0,
        platformCommissionFixed: 0.50,
      );
      final res = RestaurantFeeShareHelper.calculateBreakdown(
        totalAmount: 29.75,
        foodAmount: 25.00,
        deliveryFee: 3.50,
        rule: rule,
      );
      expect(res.commissionAmount, 3.00);
      expect(res.restaurantTransferAmount, 22.00);
      expect(res.driverDeliveryShare, 3.50);
      expect(res.openFoodNetShare, 4.25);
      expect(res.platformShareAmount, 7.75);
    });

    test('stripeFeeMode split_50 and restaurant deduct expected Stripe shares', () {
      const split50Rule = RestaurantFeeShareRule(
        feeShareMode: FeeShareModes.foodOnly,
        stripeFeeMode: StripeFeeModes.split50,
      );
      final split50Res = RestaurantFeeShareHelper.calculateBreakdown(
        totalAmount: 29.75,
        foodAmount: 25.00,
        deliveryFee: 3.50,
        rule: split50Rule,
      );
      expect(split50Res.restaurantStripeFee, 0.35);
      expect(split50Res.restaurantTransferAmount, 24.65);
      expect(split50Res.platformShareAmount, 5.10);

      const restoRule = RestaurantFeeShareRule(
        feeShareMode: FeeShareModes.foodOnly,
        stripeFeeMode: StripeFeeModes.restaurant,
      );
      final restoRes = RestaurantFeeShareHelper.calculateBreakdown(
        totalAmount: 29.75,
        foodAmount: 25.00,
        deliveryFee: 3.50,
        rule: restoRule,
      );
      expect(restoRes.restaurantStripeFee, 0.70);
      expect(restoRes.restaurantTransferAmount, 24.30);
      expect(restoRes.platformShareAmount, 5.45);
    });

    test('restaurantReceivesDeliveryFee adds delivery fee to restaurant transfer and zeroes driverDeliveryShare', () {
      const rule = RestaurantFeeShareRule(
        feeShareMode: FeeShareModes.foodOnly,
        restaurantReceivesDeliveryFee: true,
      );
      final res = RestaurantFeeShareHelper.calculateBreakdown(
        totalAmount: 29.75,
        foodAmount: 25.00,
        deliveryFee: 3.50,
        rule: rule,
      );
      expect(res.restaurantTransferAmount, 28.50);
      expect(res.driverDeliveryShare, 0.00);
      expect(res.openFoodNetShare, 1.25);
      expect(res.platformShareAmount, 1.25);
    });

    test('full_total mode transfers 100% minus optional Stripe fee share', () {
      const fullPlatform = RestaurantFeeShareRule(feeShareMode: FeeShareModes.fullTotal);
      final r1 = RestaurantFeeShareHelper.calculateBreakdown(
        totalAmount: 29.75,
        foodAmount: 25.00,
        deliveryFee: 3.50,
        rule: fullPlatform,
      );
      expect(r1.restaurantTransferAmount, 29.75);
      expect(r1.driverDeliveryShare, 0.00);
      expect(r1.openFoodNetShare, 0.00);
      expect(r1.platformShareAmount, 0.00);

      const fullRestoStripe = RestaurantFeeShareRule(
        feeShareMode: FeeShareModes.fullTotal,
        stripeFeeMode: StripeFeeModes.restaurant,
      );
      final r2 = RestaurantFeeShareHelper.calculateBreakdown(
        totalAmount: 29.75,
        foodAmount: 25.00,
        deliveryFee: 3.50,
        rule: fullRestoStripe,
      );
      expect(r2.restaurantTransferAmount, 29.05);
      expect(r2.driverDeliveryShare, 0.00);
      expect(r2.openFoodNetShare, 0.70);
      expect(r2.platformShareAmount, 0.70);
    });

    test('extreme commission clamps restaurant share cleanly to zero', () {
      const rule = RestaurantFeeShareRule(
        feeShareMode: FeeShareModes.commission,
        platformCommissionPercent: 100.0,
        platformCommissionFixed: 15.0,
        stripeFeeMode: StripeFeeModes.restaurant,
      );
      final res = RestaurantFeeShareHelper.calculateBreakdown(
        totalAmount: 29.75,
        foodAmount: 25.00,
        deliveryFee: 3.50,
        rule: rule,
      );
      expect(res.restaurantTransferAmount, 0.0);
      expect(res.platformShareAmount, 29.75);
    });

    test('RestaurantModel applies 22% commission defaults when missing, preserves explicit 0/food_only, and validates invalid data', () {
      final defaultResto = RestaurantModel.fromJson({
        'id': 'r_default',
        'name': 'Default Resto',
        'imageUrl': '',
      });
      expect(defaultResto.feeShareMode, FeeShareModes.commission);
      expect(defaultResto.platformCommissionPercent, 22.0);
      expect(defaultResto.platformCommissionFixed, 0.0);
      expect(defaultResto.stripeFeeMode, StripeFeeModes.platform);
      expect(defaultResto.restaurantReceivesDeliveryFee, isFalse);

      final explicitZero = RestaurantModel.fromJson({
        'id': 'r_zero',
        'name': 'Zero Commission Resto',
        'imageUrl': '',
        'feeShareMode': 'food_only',
        'platformCommissionPercent': 0,
      });
      expect(explicitZero.feeShareMode, FeeShareModes.foodOnly);
      expect(explicitZero.platformCommissionPercent, 0.0);

      final resto = RestaurantModel.fromJson({
        'id': 'r_1',
        'name': 'Ti Case',
        'imageUrl': '',
        'feeShareMode': 'commission',
        'platformCommissionPercent': 12.5,
        'platformCommissionFixed': 1.25,
        'stripeFeeMode': 'split_50',
        'restaurantReceivesDeliveryFee': true,
      });
      final json = resto.toJson();
      expect(json['feeShareMode'], FeeShareModes.commission);
      expect(json['platformCommissionPercent'], 12.5);
      expect(json['platformCommissionFixed'], 1.25);
      expect(json['stripeFeeMode'], StripeFeeModes.split50);
      expect(json['restaurantReceivesDeliveryFee'], isTrue);

      final invalid = RestaurantModel.fromJson({
        'id': 'r_2',
        'name': 'Invalid Values',
        'imageUrl': '',
        'feeShareMode': 'unknown_mode',
        'platformCommissionPercent': 150,
        'platformCommissionFixed': -10,
        'stripeFeeMode': 'weird',
      });
      expect(invalid.feeShareMode, FeeShareModes.commission);
      expect(invalid.platformCommissionPercent, 100.0);
      expect(invalid.platformCommissionFixed, 0.0);
      expect(invalid.stripeFeeMode, StripeFeeModes.platform);
      expect(invalid.restaurantReceivesDeliveryFee, isFalse);
    });
  });

  group('TaxDeclarationHelper Tests', () {
    test('standard Martinique order computes Restaurant CA3 & Platform CA3 figures accurately', () {
      final order = OrderModel(
        id: 'ord_tax_1',
        userId: 'cust_1',
        restaurantId: 'resto_1',
        restaurantName: 'Le Grill Créole',
        status: 3,
        totalAmount: 29.75,
        subtotalAmount: 25.00,
        deliveryFee: 3.50,
        managementFee: 1.25,
        smallOrderFee: 0.0,
        restaurantAmount: 19.50,
        platformShareAmount: 10.25,
        feeShareMode: FeeShareModes.commission,
        driverId: 'drv_1',
        createdAt: DateTime(2026, 11, 25, 12, 0),
        deliveredAt: DateTime(2026, 11, 25, 12, 30),
        items: [
          {'name': 'Colombo', 'quantity': 2, 'price': 12.50, 'vatRate': 2.1},
        ],
      );

      final restoSummary = TaxDeclarationHelper.buildRestaurantTaxSummary(
        restaurantId: 'resto_1',
        restaurantName: 'Le Grill Créole',
        orders: [order],
        territory: TaxTerritory.dromMartiniqueGuadeloupeReunion,
        regime: RestaurantTaxRegime.reelAssujettiTva,
      );
      expect(restoSummary.ordersCount, 1);
      expect(restoSummary.taxableSalesTtc, 25.00);
      expect(restoSummary.taxableSalesHt, 24.49);
      expect(restoSummary.collectedVatTotal, 0.51);
      expect(restoSummary.commissionTtc, 5.50);
      expect(restoSummary.commissionHt, 5.07);
      expect(restoSummary.deductibleCommissionVat, 0.43);
      expect(restoSummary.netVatDue, 0.08);
      expect(restoSummary.netTransferredStripe, 19.50);

      final platformSummary = TaxDeclarationHelper.buildPlatformTaxSummary(
        orders: [order],
        restaurantsById: {
          'resto_1': RestaurantModel(id: 'resto_1', name: 'Le Grill Créole', imageUrl: ''),
        },
        territory: TaxTerritory.dromMartiniqueGuadeloupeReunion,
        deliveryTaxMode: PlatformDeliveryTaxMode.mandatePassThrough,
      );
      expect(platformSummary.totalGmvTtc, 29.75);
      expect(platformSummary.totalRestaurantTransfers, 19.50);
      expect(platformSummary.totalDriverPayouts, 3.50);
      expect(platformSummary.openFoodRevenueTtc, 6.75);
      expect(platformSummary.openFoodRevenueHt, 6.22);
      expect(platformSummary.openFoodCollectedVat, 0.53);
      expect(
        TaxDeclarationHelper.roundCurrency(
          platformSummary.totalRestaurantTransfers +
              platformSummary.totalDriverPayouts +
              platformSummary.openFoodRevenueTtc,
        ),
        29.75,
      );
    });

    test('multi-rate order with promo discount scales VAT buckets pro-rata cleanly', () {
      final order = OrderModel(
        id: 'ord_tax_multi',
        userId: 'cust_1',
        restaurantId: 'resto_1',
        restaurantName: 'Ti Case',
        status: 3,
        totalAmount: 31.35,
        subtotalAmount: 30.00,
        discountAmount: 3.00,
        deliveryFee: 2.85,
        managementFee: 1.50,
        driverId: 'drv_1',
        createdAt: DateTime(2026, 11, 25, 13, 0),
        items: [
          {'name': 'Plat créole', 'quantity': 1, 'price': 20.00, 'vatRate': 2.1},
          {'name': 'Bière locale', 'quantity': 1, 'price': 10.00, 'vatRate': 8.5},
        ],
      );

      final summary = TaxDeclarationHelper.buildRestaurantTaxSummary(
        restaurantId: 'resto_1',
        restaurantName: 'Ti Case',
        orders: [order],
        territory: TaxTerritory.dromMartiniqueGuadeloupeReunion,
        regime: RestaurantTaxRegime.reelAssujettiTva,
      );
      expect(summary.taxableSalesTtc, 27.00);
      expect(summary.vatBreakdown.length, 2);

      final row21 = summary.vatBreakdown.firstWhere((r) => r.vatRate == 2.1);
      final row85 = summary.vatBreakdown.firstWhere((r) => r.vatRate == 8.5);
      expect(row21.totalTtc, 18.00);
      expect(TaxDeclarationHelper.roundCurrency(row21.baseHt + row21.vatAmount), row21.totalTtc);
      expect(row85.totalTtc, 9.00);
      expect(TaxDeclarationHelper.roundCurrency(row85.baseHt + row85.vatAmount), row85.totalTtc);
    });

    test('platformResold delivery mode includes delivery fees in OpenFood CA & VAT', () {
      final order = OrderModel(
        id: 'ord_tax_del',
        userId: 'cust_1',
        restaurantId: 'resto_1',
        restaurantName: 'Le Grill',
        status: 3,
        totalAmount: 29.75,
        subtotalAmount: 25.00,
        deliveryFee: 3.50,
        managementFee: 1.25,
        restaurantAmount: 19.50,
        platformShareAmount: 10.25,
        feeShareMode: FeeShareModes.commission,
        driverId: 'drv_1',
        createdAt: DateTime(2026, 11, 25, 14, 0),
        items: [
          {'name': 'Menu', 'quantity': 1, 'price': 25.00, 'vatRate': 2.1},
        ],
      );

      final platformSummary = TaxDeclarationHelper.buildPlatformTaxSummary(
        orders: [order],
        territory: TaxTerritory.dromMartiniqueGuadeloupeReunion,
        deliveryTaxMode: PlatformDeliveryTaxMode.platformResold,
      );
      expect(platformSummary.includedDeliveryTtc, 3.50);
      expect(platformSummary.openFoodRevenueTtc, 10.25);
    });

    test('franchise en base and micro-entreprise regimes compute zero VAT and URSSAF estimates', () {
      final order = OrderModel(
        id: 'ord_tax_micro',
        userId: 'cust_1',
        restaurantId: 'resto_1',
        restaurantName: 'Snack Léo',
        status: 3,
        totalAmount: 29.75,
        subtotalAmount: 25.00,
        deliveryFee: 3.50,
        managementFee: 1.25,
        driverId: 'drv_1',
        createdAt: DateTime(2026, 11, 25, 15, 0),
        items: [
          {'name': 'Bokits', 'quantity': 2, 'price': 12.50, 'vatRate': 2.1},
        ],
      );

      final franchise = TaxDeclarationHelper.buildRestaurantTaxSummary(
        restaurantId: 'resto_1',
        restaurantName: 'Snack Léo',
        orders: [order],
        regime: RestaurantTaxRegime.franchiseBaseTva,
      );
      expect(franchise.collectedVatTotal, 0.0);
      expect(franchise.netVatDue, 0.0);

      final micro = TaxDeclarationHelper.buildRestaurantTaxSummary(
        restaurantId: 'resto_1',
        restaurantName: 'Snack Léo',
        orders: [order],
        regime: RestaurantTaxRegime.microEntrepriseVente,
        includeVersementLiberatoire: true,
      );
      expect(micro.collectedVatTotal, 0.0);
      expect(micro.estimatedUrssaf, 3.08);
      expect(micro.estimatedVersementLiberatoire, 0.25);
      expect(micro.totalEstimatedMicroTaxes, 3.33);
    });

    test('status filtering excludes pending (0) and cancelled (4), counts cancelled, and optionally includes in-progress', () {
      OrderModel withStatus(String id, int status) => OrderModel(
            id: id,
            userId: 'cust_1',
            restaurantId: 'r_1',
            restaurantName: 'Resto',
            status: status,
            totalAmount: 20.0,
            subtotalAmount: 20.0,
            createdAt: DateTime(2026, 11, 25, 16, 0),
            items: [
              {'name': 'Plat', 'quantity': 1, 'price': 20.0, 'vatRate': 2.1},
            ],
          );

      final orders = [
        withStatus('o_pending', 0),
        withStatus('o_prep', 1),
        withStatus('o_route', 2),
        withStatus('o_done', 3),
        withStatus('o_cancel1', 4),
        withStatus('o_cancel2', 4),
      ];

      final deliveredOnly = TaxDeclarationHelper.buildRestaurantTaxSummary(
        restaurantId: 'r_1',
        restaurantName: 'Resto',
        orders: orders,
        includeInProgress: false,
      );
      expect(deliveredOnly.ordersCount, 1);
      expect(deliveredOnly.cancelledOrdersCount, 2);

      final withInProgress = TaxDeclarationHelper.buildRestaurantTaxSummary(
        restaurantId: 'r_1',
        restaurantName: 'Resto',
        orders: orders,
        includeInProgress: true,
      );
      expect(withInProgress.ordersCount, 3);
      expect(withInProgress.cancelledOrdersCount, 2);
    });

    test('legacy order missing vatRate/priceHT/deliveryFee/restaurantAmount falls back cleanly without NaN', () {
      final legacy = OrderModel(
        id: 'ord_legacy_tax',
        userId: 'cust_1',
        restaurantId: 'r_1',
        restaurantName: 'Ancien Resto',
        status: 3,
        totalAmount: 24.00,
        createdAt: DateTime(2026, 11, 10, 12, 0),
        items: [
          {'name': 'Ancien plat', 'quantity': 2, 'price': 10.00},
        ],
      );

      final summary = TaxDeclarationHelper.buildRestaurantTaxSummary(
        restaurantId: 'r_1',
        restaurantName: 'Ancien Resto',
        orders: [legacy],
        territory: TaxTerritory.dromMartiniqueGuadeloupeReunion,
        regime: RestaurantTaxRegime.reelAssujettiTva,
      );
      expect(summary.ordersCount, 1);
      expect(summary.taxableSalesTtc, 20.00);
      expect(summary.taxableSalesHt.isNaN, isFalse);
      expect(summary.collectedVatTotal.isNaN, isFalse);
      expect(summary.netTransferredStripe, 15.60);
    });

    test('restaurant and platform tax CSV exports include UTF-8 BOM, semicolon, decimal comma, and amounts', () {
      final order = OrderModel(
        id: 'csvtax001',
        userId: 'cust_1',
        restaurantId: 'r_1',
        restaurantName: 'Chez Paul',
        status: 3,
        totalAmount: 29.75,
        subtotalAmount: 25.00,
        deliveryFee: 3.50,
        managementFee: 1.25,
        restaurantAmount: 19.50,
        platformShareAmount: 10.25,
        feeShareMode: FeeShareModes.commission,
        driverId: 'drv_1',
        createdAt: DateTime(2026, 11, 27, 12, 0),
        deliveredAt: DateTime(2026, 11, 27, 12, 30),
        items: [
          {'name': 'Poulet Boucané', 'quantity': 1, 'price': 25.00, 'vatRate': 2.1},
        ],
      );

      final restoSummary = TaxDeclarationHelper.buildRestaurantTaxSummary(
        restaurantId: 'r_1',
        restaurantName: 'Chez Paul',
        orders: [order],
      );
      final restoCsv = TaxDeclarationHelper.generateRestaurantTaxSummaryCsv(
        summary: restoSummary,
        periodLabel: 'Novembre 2026',
        territory: TaxTerritory.dromMartiniqueGuadeloupeReunion,
        regime: RestaurantTaxRegime.reelAssujettiTva,
      );
      expect(restoCsv.startsWith('\uFEFF'), isTrue);
      expect(restoCsv, contains('24,49;0,51;25,00'));
      expect(restoCsv, contains(';19,50;'));

      final platformSummary = TaxDeclarationHelper.buildPlatformTaxSummary(orders: [order]);
      final platformCsv = TaxDeclarationHelper.generatePlatformTaxSummaryCsv(
        summary: platformSummary,
        periodLabel: 'Novembre 2026',
        territory: TaxTerritory.dromMartiniqueGuadeloupeReunion,
        deliveryTaxMode: PlatformDeliveryTaxMode.mandatePassThrough,
      );
      expect(platformCsv.startsWith('\uFEFF'), isTrue);
      expect(platformCsv, contains('TOTAL CA OPENFOOD À DÉCLARER (CA3);8,5 %;6,22;0,53;6,75'));
    });
  });

  group('OrderModel Email & Invoice Metadata Tests', () {
    test('shortOrderNumber, displayInvoiceNumber and toMap preserve email/invoice metadata', () {
      final created = DateTime.utc(2026, 12, 2, 10, 15);
      final order = OrderModel(
        id: 'ord9ab8765xyz',
        userId: 'usr_1',
        restaurantId: 'rst_1',
        restaurantName: 'Le Grill Créole',
        status: 3,
        totalAmount: 24.50,
        items: const [
          {'name': 'Colombo', 'quantity': 2, 'price': 12.25}
        ],
        createdAt: created,
        customerEmail: 'client@openfood.fr',
        confirmationEmailSentAt: created,
        invoiceEmailSentAt: created.add(const Duration(minutes: 35)),
      );

      expect(order.shortOrderNumber, 'ORD9AB87');
      expect(order.displayInvoiceNumber, 'FAC-20261202-ORD9AB');

      final map = order.toMap();
      expect(map['customerEmail'], 'client@openfood.fr');
      expect(map['confirmationEmailSentAt'], isNotNull);
      expect(map['invoiceEmailSentAt'], isNotNull);
      expect(map.containsKey('invoiceNumber'), isFalse);

      final explicitInvoice = OrderModel(
        id: 'ab12',
        userId: 'usr_1',
        restaurantId: 'rst_1',
        restaurantName: 'Chez Paul',
        status: 3,
        totalAmount: 10.0,
        items: const [],
        createdAt: created,
        invoiceNumber: 'FAC-CUSTOM-001',
      );
      expect(explicitInvoice.shortOrderNumber, 'AB12');
      expect(explicitInvoice.displayInvoiceNumber, 'FAC-CUSTOM-001');
      expect(explicitInvoice.toMap()['invoiceNumber'], 'FAC-CUSTOM-001');
    });

    test('Separate Charges & Transfers: Capri-Sun split + J+5 restaurant transfer eligibility', () {
      // Exact case: product 1.12 €, delivery 2.50 €, smallOrderFee 2.00 €, service 0.06 €, total 5.68 €
      final breakdown = RestaurantFeeShareHelper.calculateBreakdown(
        totalAmount: 5.68,
        foodAmount: 1.12,
        deliveryFee: 2.50,
        rule: const RestaurantFeeShareRule(),
      );
      expect(breakdown.restaurantTransferAmount, 0.87);
      expect(breakdown.driverDeliveryShare, 2.50);
      expect(breakdown.openFoodNetShare, 2.31);
      expect(breakdown.platformShareAmount, 4.81);
      expect(DriverPayoutHelper.calculatePayout(2.50), 2.50);

      final delivered6DaysAgo = DateTime.now().subtract(const Duration(days: 6));
      final dueOrder = OrderModel(
        id: 'caprisun_due_01',
        userId: 'u1',
        restaurantId: 'r1',
        restaurantName: 'QG StreetFood',
        status: 3,
        totalAmount: 5.68,
        items: const [{'name': 'Capri-Sun', 'quantity': 1, 'price': 1.12}],
        createdAt: delivered6DaysAgo,
        deliveredAt: delivered6DaysAgo,
        deliveryFee: 2.50,
        smallOrderFee: 2.00,
        managementFee: 0.06,
        stripeConnectMode: 'separate_charges_and_transfers',
        restaurantTransferStatus: 'scheduled',
      );
      expect(dueOrder.isRestaurantTransferDue, isTrue);

      final delivered2DaysAgo = DateTime.now().subtract(const Duration(days: 2));
      final recentOrder = OrderModel(
        id: 'caprisun_wait_02',
        userId: 'u1',
        restaurantId: 'r1',
        restaurantName: 'QG StreetFood',
        status: 3,
        totalAmount: 5.68,
        items: const [],
        createdAt: delivered2DaysAgo,
        deliveredAt: delivered2DaysAgo,
      );
      expect(recentOrder.isRestaurantTransferDue, isFalse);
      expect(
        recentOrder.restaurantTransferEligibleAt,
        delivered2DaysAgo.add(const Duration(days: 5)),
      );

      final heldOrder = OrderModel(
        id: 'caprisun_hold_03',
        userId: 'u1',
        restaurantId: 'r1',
        restaurantName: 'QG StreetFood',
        status: 3,
        totalAmount: 5.68,
        items: const [],
        createdAt: delivered6DaysAgo,
        deliveredAt: delivered6DaysAgo,
        payoutHold: true,
        payoutHoldReason: 'Plat manquant',
        refundedAmount: 2.00,
        stripeRefundId: 're_test_1',
      );
      expect(heldOrder.isRestaurantTransferDue, isFalse);
      final heldMap = heldOrder.toMap();
      expect(heldMap['payoutHold'], isTrue);
      expect(heldMap['payoutHoldReason'], 'Plat manquant');
      expect(heldMap['refundedAmount'], 2.00);
      expect(heldMap['stripeRefundId'], 're_test_1');
    });

    test('Capri-Sun 5.90 EUR split (5% on full base 5.62) and legacy 5.68 EUR (3.07 inflated payout) reconciliation', () {
      // 1. New 5.90 EUR Capri-Sun order (1.12 food + 2.50 delivery + 2.00 smallOrder + 0.28 service 5% of 5.62)
      final newOrder = OrderModel(
        id: 'caprisun_590',
        userId: 'u1',
        restaurantId: 'r1',
        restaurantName: 'QG StreetFood',
        status: 3,
        totalAmount: 5.90,
        subtotalAmount: 1.12,
        deliveryFee: 2.50,
        smallOrderFee: 2.00,
        managementFee: 0.28,
        driverId: 'drv_1',
        createdAt: DateTime(2026, 12, 4, 12, 0),
        deliveredAt: DateTime(2026, 12, 4, 12, 20),
        items: const [
          {'name': 'Capri-Sun', 'quantity': 1, 'price': 1.12, 'vatRate': 2.1},
        ],
      );
      final newPlatform = TaxDeclarationHelper.buildPlatformTaxSummary(orders: [newOrder]);
      expect(newPlatform.totalGmvTtc, 5.90);
      expect(newPlatform.totalRestaurantTransfers, 0.87);
      expect(newPlatform.totalDriverPayouts, 2.50);
      expect(newPlatform.totalCommissionTtc, 0.25);
      expect(newPlatform.totalServiceFeesTtc, 2.28);
      expect(newPlatform.openFoodRevenueTtc, 2.53);
      expect(
        TaxDeclarationHelper.roundCurrency(
          newPlatform.totalGmvTtc -
              newPlatform.totalRestaurantTransfers -
              newPlatform.totalDriverPayouts -
              newPlatform.openFoodRevenueTtc,
        ),
        0.00,
      );

      // 2. Legacy Dec 1 5.68 EUR order missing deliveryFee/smallOrderFee/managementFee and with unpaid 3.07 driverPayout
      final legacyOrder = OrderModel(
        id: 'caprisun_legacy_568',
        userId: 'u1',
        restaurantId: 'r1',
        restaurantName: 'QG StreetFood',
        status: 3,
        totalAmount: 5.68,
        driverId: 'drv_1',
        driverPayout: 3.07,
        driverPaid: false,
        deliveryAddress: 'Fort-de-France',
        createdAt: DateTime(2026, 12, 1, 1, 36),
        deliveredAt: DateTime(2026, 12, 1, 2, 0),
        items: const [
          {'name': 'Capri-Sun', 'quantity': 1, 'price': 1.12, 'vatRate': 2.1},
        ],
      );
      expect(DriverPayoutHelper.resolveOrderPayout(legacyOrder), 2.50);
      final legacyPlatform = TaxDeclarationHelper.buildPlatformTaxSummary(orders: [legacyOrder]);
      expect(legacyPlatform.totalGmvTtc, 5.68);
      expect(legacyPlatform.totalRestaurantTransfers, 0.87);
      expect(legacyPlatform.totalDriverPayouts, 2.50);
      expect(legacyPlatform.totalServiceFeesTtc, 2.06);
      expect(legacyPlatform.openFoodRevenueTtc, 2.31);
      expect(
        TaxDeclarationHelper.roundCurrency(
          legacyPlatform.totalGmvTtc -
              legacyPlatform.totalRestaurantTransfers -
              legacyPlatform.totalDriverPayouts -
              legacyPlatform.openFoodRevenueTtc,
        ),
        0.00,
      );
    });

    test('PromoCodeModel fundedBy serialization and delivery_fee override to openfood', () {
      final sharedDefault = PromoCodeModel.fromJson({
        'id': 'p1',
        'code': 'WELCOME5',
        'type': 'fixed',
        'value': 5,
      });
      expect(sharedDefault.fundedBy, PromoFundedBy.shared);
      expect(sharedDefault.effectiveFundedBy, PromoFundedBy.shared);

      final openfoodPromo = PromoCodeModel(
        id: 'p2',
        code: 'OPEN5',
        type: PromotionType.fixed,
        value: 5,
        fundedBy: PromoFundedBy.openfood,
      );
      expect(openfoodPromo.toJson()['fundedBy'], 'openfood');
      expect(PromoCodeModel.fromJson(openfoodPromo.toJson()).fundedBy, PromoFundedBy.openfood);

      final deliveryPromoForced = PromoCodeModel(
        id: 'p3',
        code: 'FREEDEL',
        type: PromotionType.fixed,
        value: 2.5,
        discountTarget: PromoTarget.delivery_fee,
        fundedBy: PromoFundedBy.restaurant,
      );
      expect(deliveryPromoForced.effectiveFundedBy, PromoFundedBy.openfood);
      expect(deliveryPromoForced.toJson()['fundedBy'], 'openfood');
    });

    test('Promo funding split (shared, openfood, restaurant, delivery_fee) & tax reconciliation', () {
      const rule = RestaurantFeeShareRule(
        feeShareMode: FeeShareModes.commission,
        platformCommissionPercent: 22.0,
      );

      // 20.00 EUR food - 5.00 EUR promo + 2.50 EUR delivery + 0.88 EUR service (5% of 17.50) = 18.38 EUR
      final sharedSplit = RestaurantFeeShareHelper.calculateBreakdown(
        totalAmount: 18.38,
        foodAmount: 15.00,
        deliveryFee: 2.50,
        foodGrossAmount: 20.00,
        discountAmount: 5.00,
        promoFundedBy: 'shared',
        rule: rule,
      );
      expect(sharedSplit.restaurantTransferAmount, 11.70);
      expect(sharedSplit.commissionAmount, 3.30);
      expect(sharedSplit.driverDeliveryShare, 2.50);
      expect(sharedSplit.openFoodNetShare, 4.18);

      final openfoodSplit = RestaurantFeeShareHelper.calculateBreakdown(
        totalAmount: 18.38,
        foodAmount: 15.00,
        deliveryFee: 2.50,
        foodGrossAmount: 20.00,
        discountAmount: 5.00,
        promoFundedBy: 'openfood',
        rule: rule,
      );
      expect(openfoodSplit.restaurantTransferAmount, 15.60);
      expect(openfoodSplit.commissionAmount, 4.40);
      expect(openfoodSplit.driverDeliveryShare, 2.50);
      expect(openfoodSplit.openFoodNetShare, 0.28);

      final restoSplit = RestaurantFeeShareHelper.calculateBreakdown(
        totalAmount: 18.38,
        foodAmount: 15.00,
        deliveryFee: 2.50,
        foodGrossAmount: 20.00,
        discountAmount: 5.00,
        promoFundedBy: 'restaurant',
        rule: rule,
      );
      expect(restoSplit.restaurantTransferAmount, 10.60);
      expect(restoSplit.commissionAmount, 4.40);
      expect(restoSplit.driverDeliveryShare, 2.50);
      expect(restoSplit.openFoodNetShare, 5.28);

      // Edge case: 100% food discount funded by OpenFood (10.00 food - 10.00 + 2.50 delivery + 0.13 = 2.63 paid)
      final fullOpenFoodSub = RestaurantFeeShareHelper.calculateBreakdown(
        totalAmount: 2.63,
        foodAmount: 0.00,
        deliveryFee: 2.50,
        foodGrossAmount: 10.00,
        discountAmount: 10.00,
        promoFundedBy: 'openfood',
        rule: rule,
      );
      expect(fullOpenFoodSub.restaurantTransferAmount, 7.80);
      expect(fullOpenFoodSub.driverDeliveryShare, 2.50);
      expect(fullOpenFoodSub.platformShareAmount, -5.17);
      expect(fullOpenFoodSub.openFoodNetShare, -7.67);

      // Delivery fee promo (20.00 food + 2.50 delivery - 2.50 delivery promo + 1.00 service = 21.00 paid)
      final deliveryOrder = OrderModel(
        id: 'promo_delivery',
        userId: 'u1',
        restaurantId: 'r1',
        restaurantName: 'QG StreetFood',
        status: 3,
        totalAmount: 21.00,
        subtotalAmount: 20.00,
        deliveryFee: 2.50,
        managementFee: 1.00,
        discountAmount: 2.50,
        promoCodeId: 'FREEDEL',
        promoFundedBy: 'openfood',
        promoTarget: 'delivery_fee',
        driverId: 'drv_1',
        createdAt: DateTime(2026, 12, 4, 14, 0),
        deliveredAt: DateTime(2026, 12, 4, 14, 25),
        items: const [
          {'name': 'Menu', 'quantity': 1, 'price': 20.00, 'vatRate': 2.1},
        ],
      );
      expect(deliveryOrder.toMap()['promoFundedBy'], 'openfood');
      expect(deliveryOrder.toMap()['promoTarget'], 'delivery_fee');
      final delSummary = TaxDeclarationHelper.buildPlatformTaxSummary(orders: [deliveryOrder]);
      expect(delSummary.totalGmvTtc, 21.00);
      expect(delSummary.totalFoodSalesTtc, 20.00);
      expect(delSummary.totalRestaurantTransfers, 15.60);
      expect(delSummary.totalDriverPayouts, 2.50);
      expect(delSummary.openFoodRevenueTtc, 2.90);
      expect(
        TaxDeclarationHelper.roundCurrency(
          delSummary.totalGmvTtc -
              delSummary.totalRestaurantTransfers -
              delSummary.totalDriverPayouts -
              delSummary.openFoodRevenueTtc,
        ),
        0.00,
      );
    });

    test('CartProvider applies delivery_fee promo against delivery fee rather than food subtotal', () async {
      SharedPreferences.setMockInitialValues({});
      final cart = CartProvider(isUserAuthenticated: () => true);
      await Future.delayed(Duration.zero);
      cart.setClickAndCollect(false);

      cart.addItem(CartItem(
        id: 'c1',
        name: 'Capri-Sun',
        priceHT: 1.10,
        vatRate: 2.1,
        quantity: 1,
        category: 'Boissons',
        restaurantId: 'r1',
        restaurantName: 'QG StreetFood',
      ));
      cart.setDistanceKm(1.0);
      cart.applyPromotion(PromoCodeModel(
        id: 'freedel',
        code: 'LIVFREE',
        type: PromotionType.fixed,
        value: 2.50,
        discountTarget: PromoTarget.delivery_fee,
        fundedBy: PromoFundedBy.restaurant,
      ));

      expect(cart.subtotalAmount, 1.12);
      expect(cart.calculateDiscount(), 2.50);
      expect(cart.isDeliveryDiscount, isTrue);
      expect(cart.effectiveDeliveryFee, 0.00);
      expect(cart.smallOrderFee, 2.00);
      expect(cart.managementFee, 0.16);
      expect(cart.totalFinal, 3.28);
    });

    test('CartProvider persists activePromotion across reload and enforces requiredRestaurantId', () async {
      SharedPreferences.setMockInitialValues({});
      final cart1 = CartProvider(isUserAuthenticated: () => true);
      await Future.delayed(Duration.zero);

      final promo = PromoCodeModel(
        id: 'promo_qg',
        code: 'BANNER5',
        type: PromotionType.fixed,
        value: 5.0,
        requiredRestaurantId: 'resto_qg',
      );
      cart1.applyPromotion(promo);
      await Future.delayed(Duration.zero);

      // Reload a new CartProvider instance backed by the same mock SharedPreferences
      final cart2 = CartProvider(isUserAuthenticated: () => true);
      await Future.delayed(Duration.zero);
      expect(cart2.activePromotion, isNotNull);
      expect(cart2.activePromotion!.code, 'BANNER5');

      // Adding an item from another restaurant yields 0 discount
      cart2.addItem(CartItem(
        id: 'p_other',
        name: 'Autre Plat',
        priceHT: 10.0,
        vatRate: 0.0,
        quantity: 1,
        category: 'Plats',
        restaurantId: 'resto_other',
        restaurantName: 'Autre Resto',
      ));
      expect(cart2.calculateDiscount(), 0.0);

      // Switching cart to the matching restaurant activates the discount
      cart2.clearCart();
      await Future.delayed(Duration.zero);
      cart2.applyPromotion(promo);
      await Future.delayed(Duration.zero);
      cart2.addItem(CartItem(
        id: 'p_qg',
        name: 'Burger QG',
        priceHT: 15.0,
        vatRate: 0.0,
        quantity: 1,
        category: 'Burgers',
        restaurantId: 'resto_qg',
        restaurantName: 'QG StreetFood',
      ));
      expect(cart2.calculateDiscount(), 5.0);
    });

    test('CarouselModel round-trips open_product and open_promo_code and parses gradient hex safely', () {
      final prodBanner = CarouselModel(
        id: 'c_prod',
        emoji: '🍔',
        title: 'Burger Vedette',
        subtitle: 'Nouveau',
        tagText: 'TOP',
        chipText: '',
        gradientColorsHex: ['#1E8B3A', '#104A1F'],
        ctaText: 'Commander',
        actionType: CarouselActionType.open_product,
        actionPayload: 'prod_123',
        targetRestaurantId: 'resto_1',
      );
      final prodDecoded = CarouselModel.fromJson(prodBanner.toJson());
      expect(prodDecoded.actionType, CarouselActionType.open_product);
      expect(prodDecoded.actionPayload, 'prod_123');
      expect(prodDecoded.targetRestaurantId, 'resto_1');

      final promoBanner = CarouselModel(
        id: 'c_promo',
        emoji: '🏷️',
        title: 'Promo -5 €',
        subtitle: 'Code',
        tagText: 'PROMO',
        chipText: '-5€',
        gradientColorsHex: ['invalid', '#FF5500'],
        ctaText: 'Activer',
        actionType: CarouselActionType.open_promo_code,
        actionPayload: 'OPEN5',
      );
      final promoDecoded = CarouselModel.fromJson(promoBanner.toJson());
      expect(promoDecoded.actionType, CarouselActionType.open_promo_code);
      expect(promoDecoded.actionPayload, 'OPEN5');

      final safeColors = CarouselActionHandler.parseGradientColors(promoDecoded.gradientColorsHex);
      expect(safeColors.length, 2);
      expect(safeColors[0], const Color(0xFFFF5500));

      final emptyFallback = CarouselActionHandler.parseGradientColors(const []);
      expect(emptyFallback, const [Color(0xFF061209), Color(0xFF1B6035)]);
    });

    test('DeliveryPricingModel defaults match legacy grid & serialize cleanly', () {
      const config = DeliveryPricingModel.defaultConfig;
      expect(config.calculateDeliveryFee(0.0), 2.50);
      expect(config.calculateDeliveryFee(2.0), 2.50);
      expect(config.calculateDeliveryFee(4.5), 4.50);
      expect(config.calculateDeliveryFee(7.0), 6.30);
      expect(config.calculateDeliveryFee(12.0), 9.60);
      expect(config.calculateDeliveryFee(14.1), -1.0);
      expect(config.calculateDeliveryFee(4.5, isClickAndCollect: true), 0.0);

      expect(
        config.calculateSmallOrderFee(
          subtotalAmount: 10.0,
          isClickAndCollect: false,
          hasItems: true,
        ),
        2.00,
      );
      expect(
        config.calculateSmallOrderFee(
          subtotalAmount: 15.0,
          isClickAndCollect: false,
          hasItems: true,
        ),
        0.00,
      );
      expect(config.calculateServiceFee(5.62), 0.28);

      final custom = DeliveryPricingModel(
        baseFee: 3.00,
        baseDistanceKm: 1.5,
        tiers: const [
          DeliveryDistanceTier(upToKm: 6.0, pricePerKm: 1.00),
        ],
        maxDeliveryDistanceKm: 10.0,
        maxDeliveryFee: 8.50,
        globalFreeDeliveryThreshold: 40.0,
        smallOrderFeeEnabled: true,
        smallOrderThreshold: 20.0,
        smallOrderFeeAmount: 2.50,
        serviceFeePercent: 6.0,
        surgeEnabled: true,
        surgeMultiplier: 1.2,
        surgeFixedAmount: 1.0,
        surgeLabel: 'Pluie',
      );
      final roundTrip = DeliveryPricingModel.fromJson(custom.toJson());
      expect(roundTrip.baseFee, 3.00);
      expect(roundTrip.tiers.length, 1);
      expect(roundTrip.maxDeliveryFee, 8.50);
      expect(roundTrip.globalFreeDeliveryThreshold, 40.0);
      expect(roundTrip.surgeLabel, 'Pluie');

      // 3 km -> 3.00 + (1.5 * 1.00) = 4.50 -> * 1.2 + 1.00 = 6.40
      expect(roundTrip.calculateDeliveryFee(3.0), 6.40);
      // 8 km -> 3.00 + 6.50 = 9.50 * 1.2 + 1.00 = 12.40 -> capped at 8.50
      expect(roundTrip.calculateDeliveryFee(8.0), 8.50);
      // Free via global threshold
      expect(roundTrip.calculateDeliveryFee(5.0, subtotalAmount: 42.0), 0.0);
      // Restaurant threshold overrides before global
      expect(
        roundTrip.calculateDeliveryFee(
          5.0,
          subtotalAmount: 25.0,
          restaurantFreeDeliveryThreshold: 20.0,
        ),
        0.0,
      );
    });

    test('CartProvider dynamically recomputes fees when DeliveryPricingModel updates', () async {
      SharedPreferences.setMockInitialValues({});
      final cart = CartProvider(isUserAuthenticated: () => true);
      await Future.delayed(Duration.zero);
      cart.setClickAndCollect(false);
      cart.setDistanceKm(2.0);
      cart.addItem(CartItem(
        id: 'p_dyn',
        name: 'Menu',
        priceHT: 12.0,
        vatRate: 0.0,
        quantity: 1,
        category: 'Menus',
        restaurantId: 'r1',
        restaurantName: 'Test Resto',
      ));

      // Default config: delivery 2.50, smallOrder 2.00 (<15), service 5% of (12+2.5+2=16.50)=0.83
      expect(cart.deliveryFee, 2.50);
      expect(cart.smallOrderFee, 2.00);
      expect(cart.managementFee, 0.83);
      expect(cart.totalFinal, 17.33);

      // Update pricing dynamically: baseFee 3.50, smallOrder disabled, serviceFeePercent 10%
      cart.updateDeliveryPricing(const DeliveryPricingModel(
        baseFee: 3.50,
        smallOrderFeeEnabled: false,
        serviceFeePercent: 10.0,
      ));
      expect(cart.deliveryFee, 3.50);
      expect(cart.smallOrderFee, 0.00);
      // service 10% of (12 + 3.50) = 1.55 -> total 17.05
      expect(cart.managementFee, 1.55);
      expect(cart.totalFinal, 17.05);
    });

    test('PromoCodeModel restrictedEmail normalization, round-trip & matchesEmail validation', () {
      final unrestricted = PromoCodeModel.fromJson({
        'id': 'p_open',
        'code': 'ALL10',
        'type': 'percentage',
        'value': 10,
      });
      expect(unrestricted.restrictedEmail, isNull);
      expect(unrestricted.matchesEmail(null), isTrue);
      expect(unrestricted.matchesEmail('someone@example.com'), isTrue);

      final restricted = PromoCodeModel(
        id: 'p_vip',
        code: 'VIPCLIENT',
        type: PromotionType.fixed,
        value: 5.0,
        restrictedEmail: '  Client.VIP@OpenFood.fr ',
      );
      final roundTrip = PromoCodeModel.fromJson(restricted.toJson());
      expect(roundTrip.restrictedEmail, 'client.vip@openfood.fr');
      expect(roundTrip.matchesEmail('client.vip@openfood.fr'), isTrue);
      expect(roundTrip.matchesEmail('  CLIENT.VIP@OPENFOOD.FR '), isTrue);
      expect(roundTrip.matchesEmail('autre@openfood.fr'), isFalse);
      expect(roundTrip.matchesEmail(null), isFalse);
      expect(roundTrip.matchesEmail('   '), isFalse);
    });

    test('OrderNotificationService & NotificationService configuration constants and payloads', () {
      expect(OrderNotificationService.endpoint, 'https://openfood.fr/api/send_order_notification.php');
      expect(NotificationService.androidChannelId, 'openfood_channel');
      expect(NotificationService.navigatorKey, isA<GlobalKey<NavigatorState>>());

      final createdPayload = OrderNotificationService.buildNotificationPayload(
        orderId: 'ord_abc_123',
        event: 'order_created',
        status: 0,
      );
      expect(createdPayload, {
        'orderId': 'ord_abc_123',
        'event': 'order_created',
        'status': 0,
      });

      final prepPayload = OrderNotificationService.buildNotificationPayload(
        orderId: 'ord_abc_123',
        event: 'status_changed',
        status: 1,
        prepTimeMinutes: 20,
      );
      expect(prepPayload, {
        'orderId': 'ord_abc_123',
        'event': 'status_changed',
        'status': 1,
        'prepTimeMinutes': 20,
      });

      final driverPayload = OrderNotificationService.buildNotificationPayload(
        orderId: 'ord_abc_123',
        event: 'driver_assigned',
        status: 2,
        driverName: '  Marc  ',
      );
      expect(driverPayload, {
        'orderId': 'ord_abc_123',
        'event': 'driver_assigned',
        'status': 2,
        'driverName': 'Marc',
      });
    });

    test('RestaurantModel visibility, disabled hiding, sales deletion rules and OpeningHoursHelper guard', () {
      final active = RestaurantModel(id: 'r1', name: 'Grill Créole', imageUrl: '');
      expect(active.isDisabled, isFalse);
      expect(active.isVisibleToCustomers, isTrue);
      expect(RestaurantModel.isHiddenMap(active.toJson()), isFalse);

      final hiddenByStatus = RestaurantModel.fromJson({
        'id': 'r2',
        'name': 'Caché Resto',
        'imageUrl': '',
        'status': 'caché',
      });
      expect(hiddenByStatus.isDisabled, isTrue);
      expect(hiddenByStatus.isVisibleToCustomers, isFalse);
      expect(RestaurantModel.isHiddenMap(hiddenByStatus.toJson()), isTrue);

      final hiddenByFlag = RestaurantModel.fromJson({
        'id': 'r3',
        'name': 'Disabled Resto',
        'imageUrl': '',
        'status': 'actif',
        'isDisabled': true,
      });
      expect(hiddenByFlag.isDisabled, isTrue);
      expect(hiddenByFlag.status, RestaurantModel.hiddenStatus);
      expect(hiddenByFlag.isVisibleToCustomers, isFalse);
      expect(RestaurantModel.isHiddenMap({'isDisabled': true, 'status': 'actif'}), isTrue);
      expect(RestaurantModel.isHiddenMap(null), isTrue);

      final tempClosed = RestaurantModel.fromJson({
        'id': 'r4',
        'name': 'Fermé Temporairement',
        'imageUrl': '',
        'status': 'inactif',
      });
      expect(tempClosed.isDisabled, isFalse);
      expect(tempClosed.isVisibleToCustomers, isTrue);

      // Sales count guard for deletion
      expect(RestaurantModel.countSalesFromOrderMaps(const []), 0);
      expect(
        RestaurantModel.countSalesFromOrderMaps([
          {'status': 4, 'paymentStatus': 'cancelled'},
          {'status': 4},
        ]),
        0,
      );
      expect(
        RestaurantModel.countSalesFromOrderMaps([
          {'status': 4, 'paymentStatus': 'cancelled'},
          {'status': 3, 'paymentStatus': 'captured'},
        ]),
        1,
      );
      expect(
        RestaurantModel.countSalesFromOrderMaps([
          {'status': 4, 'paymentStatus': 'captured_manual_override'},
        ]),
        1,
      );
      expect(
        RestaurantModel.countSalesFromOrderMaps([
          {'status': 0, 'paymentStatus': 'pending'},
        ]),
        1,
      );

      // OpeningHoursHelper treats hidden status as unavailable/closed
      final sharedHiddenStatus = OpeningHoursHelper.getStatus(null, manualStatus: 'caché');
      expect(sharedHiddenStatus.isOpen, isFalse);
      final mobileHiddenStatus = mobile_hours.OpeningHoursHelper.getStatus(null, manualStatus: 'caché');
      expect(mobileHiddenStatus.isOpen, isFalse);

      // Product visibility filtering
      final visibleKeys = {'r1', 'grill créole'};
      expect(
        DatabaseService.isProductFromVisibleRestaurant({'restaurantId': 'r1 · Grill Créole'}, visibleKeys),
        isTrue,
      );
      expect(
        DatabaseService.isProductFromVisibleRestaurant({'restaurantId': 'r2', 'restaurantName': 'Caché Resto'}, visibleKeys),
        isFalse,
      );
    });

    test('MenuTypeModel pricing (+EUR, +%), rounding (,49 / ,99), custom manual price and serialization', () {
      // +3.50 EUR with .99 rounding on 8.50 base -> raw 12.00 -> 11.99
      final fixedMenu99 = MenuTypeModel(
        id: 'm_classique',
        name: 'Menu Classique',
        pricingMode: MenuPricingModes.fixedAmount,
        pricingValue: 3.50,
        roundingMode: MenuRoundingModes.end99,
        contentGroups: [
          ProductModifierGroup(
            id: 'g_boisson',
            name: 'Boisson',
            options: [ProductModifierOption(id: 'o_coca', name: 'Coca 33cl')],
          ),
        ],
      );
      expect(fixedMenu99.computeMenuPriceTTC(8.50), 11.99);
      // 11.00 + 3.50 = 14.50 -> closest .99 is 14.99 (diff 0.49 vs 13.99 diff 0.51)
      expect(fixedMenu99.computeMenuPriceTTC(11.00), 14.99);

      // +25% with .49 rounding on 10.00 -> raw 12.50 -> 12.49
      final pctMenu49 = MenuTypeModel(
        id: 'm_xl',
        name: 'Menu XL',
        pricingMode: MenuPricingModes.percentage,
        pricingValue: 25.0,
        roundingMode: MenuRoundingModes.end49,
      );
      expect(pctMenu49.computeMenuPriceTTC(10.00), 12.49);

      // .49 or .99 picks closest psychological ending and never drops below basePriceTTC
      expect(MenuTypeModel.applyRounding(11.20, MenuRoundingModes.end49Or99, minFloor: 10.0), 10.99);
      expect(MenuTypeModel.applyRounding(11.30, MenuRoundingModes.end49Or99, minFloor: 10.0), 11.49);
      expect(MenuTypeModel.applyRounding(11.80, MenuRoundingModes.end49Or99, minFloor: 10.0), 11.99);
      expect(MenuTypeModel.applyRounding(10.10, MenuRoundingModes.end99, minFloor: 10.0), 10.99);

      // Manual custom menu price overrides default calculation and rounding
      expect(fixedMenu99.computeMenuPriceTTC(11.00, customMenuPriceTTC: 13.50), 13.50);

      // Delta HT yields exact TTC target after VAT
      final deltaHT = fixedMenu99.computeMenuDeltaHT(
        basePriceHT: 10.0 / 1.1,
        vatRate: 10.0,
        customMenuPriceTTC: 13.50,
      );
      final recomputedTTC = MenuTypeModel.round2(((10.0 / 1.1) + deltaHT) * 1.1);
      expect(recomputedTTC, 13.50);

      // RestaurantModel and ProductModel serialize & deserialize menuTypes / menuConfigs cleanly
      final resto = RestaurantModel(
        id: 'r_menu',
        name: 'Burger House',
        imageUrl: '',
        menuTypes: [fixedMenu99, pctMenu49],
      );
      final restoRoundTrip = RestaurantModel.fromJson(resto.toJson());
      expect(restoRoundTrip.menuTypes.length, 2);
      expect(restoRoundTrip.menuTypes.first.name, 'Menu Classique');
      expect(restoRoundTrip.menuTypes.first.contentGroups.first.options.first.name, 'Coca 33cl');

      final prod = ProductModel(
        id: 'p_burger',
        restaurantId: 'r_menu',
        category: 'Burgers',
        name: 'Double Cheese',
        description: '',
        image: '',
        priceHT: 9.0,
        vatRate: 10.0,
        menuConfigs: const [
          ProductMenuOptionConfig(menuTypeId: 'm_classique', enabled: true, customMenuPriceTTC: 12.90),
          ProductMenuOptionConfig(menuTypeId: 'm_xl', enabled: true),
        ],
      );
      final prodRoundTrip = ProductModel.fromJson(prod.toJson());
      expect(prodRoundTrip.menuConfigs.length, 2);
      expect(prodRoundTrip.menuConfigs.first.customMenuPriceTTC, 12.90);
      expect(prodRoundTrip.menuConfigs.last.customMenuPriceTTC, isNull);
    });

    test('InventorySyncHelper propagates stock status across menuTypes and product modifierGroups', () {
      expect(InventorySyncHelper.normalizeName('  Coca-Cola   33 cl '), 'coca cola 33 cl');

      final menuNormal = MenuTypeModel(
        id: 'm_normal',
        name: 'Menu Normal',
        contentGroups: [
          ProductModifierGroup(
            id: 'g_boisson',
            name: 'Boisson',
            options: [
              // Linked explicitly
              ProductModifierOption(
                id: 'o_fanta',
                name: 'Fanta 33cl',
                linkedInventoryItemId: 'inv_fanta',
                isAvailable: true,
              ),
              // Unlinked option matching by normalized name
              ProductModifierOption(
                id: 'o_coca',
                name: '  Coca-Cola 33cl ',
                linkedInventoryItemId: null,
                isAvailable: true,
              ),
            ],
          ),
        ],
      );

      // Marking inv_fanta out of stock updates menu option via ID
      final menuFantaOut = InventorySyncHelper.applyAvailabilityToMenuTypes(
        [menuNormal],
        inventoryItemId: 'inv_fanta',
        inventoryItemName: 'Fanta 33cl',
        isAvailable: false,
      );
      expect(menuFantaOut.changed, isTrue);
      expect(menuFantaOut.updatedCount, 1);
      expect(menuFantaOut.menuTypes.first.contentGroups.first.options[0].isAvailable, isFalse);
      expect(menuFantaOut.menuTypes.first.contentGroups.first.options[1].isAvailable, isTrue);

      // Marking inv_coca out of stock heals missing linkedInventoryItemId by normalized name
      final menuCocaOut = InventorySyncHelper.applyAvailabilityToMenuTypes(
        menuFantaOut.menuTypes,
        inventoryItemId: 'inv_coca',
        inventoryItemName: 'coca-cola 33cl',
        isAvailable: false,
      );
      expect(menuCocaOut.changed, isTrue);
      expect(menuCocaOut.updatedCount, 1);
      final cocaOpt = menuCocaOut.menuTypes.first.contentGroups.first.options[1];
      expect(cocaOpt.isAvailable, isFalse);
      expect(cocaOpt.linkedInventoryItemId, 'inv_coca');

      expect(
        InventorySyncHelper.countMenuTypesUsingItem(
          menuCocaOut.menuTypes,
          inventoryItemId: 'inv_coca',
          inventoryItemName: 'Coca-Cola 33cl',
        ),
        1,
      );

      // Re-enabling stock propagates back to true and unlinking clears dangling IDs
      final prodGroupsRes = InventorySyncHelper.applyAvailabilityToGroups(
        menuCocaOut.menuTypes.first.contentGroups,
        inventoryItemId: 'inv_coca',
        inventoryItemName: 'Coca-Cola 33cl',
        isAvailable: true,
      );
      expect(prodGroupsRes.changed, isTrue);
      expect(prodGroupsRes.groups.first.options[1].isAvailable, isTrue);

      final unlinkedMenus = InventorySyncHelper.unlinkInventoryItemFromMenuTypes(
        menuCocaOut.menuTypes,
        'inv_fanta',
      );
      expect(unlinkedMenus.changed, isTrue);
      expect(unlinkedMenus.menuTypes.first.contentGroups.first.options[0].linkedInventoryItemId, isNull);
    });

    test('CategoryModel parentCategoryIds, AppParentCategoriesConfig & ParentCategoryMatchHelper matching', () {
      final config = AppParentCategoriesConfig.fromJson(null);
      expect(config.activeItems.length, 6);
      expect(config.activeItems.first.id, 'grillades');

      final burgerParent = config.activeItems.firstWhere((c) => c.id == 'burger');
      final grillParent = config.activeItems.firstWhere((c) => c.id == 'grillades');

      final catBurgers = CategoryModel.fromJson({
        'id': '4Iq0sM3aFlmED2yzhHkY',
        'name': 'Burgers',
        'parentCategoryIds': ['burger'],
      });
      final catWraps = CategoryModel.fromJson({
        'id': 'JdtnnE2CjBSaeBzP0X1G',
        'name': 'Wraps',
        'parentCategoryIds': ['burger', 'grillades'],
      });
      final catPoulet = CategoryModel.fromJson({
        'id': 'coHoheCTccGWcInbZShz',
        'name': 'Poulet',
        'parentCategoryId': 'grillades',
      });
      final dishCats = [catBurgers, catWraps, catPoulet];

      expect(catBurgers.toJson()['parentCategoryIds'], ['burger']);
      expect(catPoulet.parentCategoryIds, ['grillades']);

      // Matches assigned child categories + direct parent name + category id (case-insensitive)
      expect(
        ParentCategoryMatchHelper.matchesProductCategory(
          'Burgers',
          parent: burgerParent,
          allDishCategories: dishCats,
        ),
        isTrue,
      );
      expect(
        ParentCategoryMatchHelper.matchesProductCategory(
          '  wraps ',
          parent: burgerParent,
          allDishCategories: dishCats,
        ),
        isTrue,
      );
      expect(
        ParentCategoryMatchHelper.matchesProductCategory(
          'burgers',
          parent: burgerParent,
          allDishCategories: dishCats,
        ),
        isTrue,
      );
      expect(
        ParentCategoryMatchHelper.matchesProductCategory(
          'Poulet',
          parent: burgerParent,
          allDishCategories: dishCats,
        ),
        isFalse,
      );
      // Multi-parent support: Wraps matches Grillades too
      expect(
        ParentCategoryMatchHelper.matchesProductCategory(
          'Wraps',
          parent: grillParent,
          allDishCategories: dishCats,
        ),
        isTrue,
      );
      // Fallback matching when parent is null
      expect(
        ParentCategoryMatchHelper.matchesProductCategory(
          'Poulet',
          fallbackCategoryName: 'Grillades',
          allDishCategories: dishCats,
        ),
        isTrue,
      );

      // Accent/diacritic folding & matchesProductCategories (category + categoryId fallback)
      expect(
        ParentCategoryMatchHelper.normalizeKey('  Boissons Alcoolisées  '),
        'boissons alcoolisees',
      );
      final catAlcool = CategoryModel.fromJson({
        'id': '0b8HP5u7TCu5tvy2KiMC',
        'name': 'Boissons Alcoolisées',
        'parentCategoryIds': ['BOISSONS'],
      });
      final boissonsParent = const AppParentCategory(
        id: 'boissons',
        name: 'Boissons',
        iconKey: 'local_drink',
        order: 5,
      );
      expect(
        ParentCategoryMatchHelper.matchesProductCategories(
          ['boissons alcoolisees', ''],
          parent: boissonsParent,
          allDishCategories: [...dishCats, catAlcool],
        ),
        isTrue,
      );
      expect(
        ParentCategoryMatchHelper.matchesProductCategories(
          ['Autre', '0b8HP5u7TCu5tvy2KiMC'],
          parent: boissonsParent,
          allDishCategories: [...dishCats, catAlcool],
        ),
        isTrue,
      );
    });
  });

  group('DeliveryReassignmentHelper Tests', () {
    OrderModel buildOrder({
      int status = 2,
      String? deliveryAddress = '12 Rue Victor Hugo, Fort-de-France',
      String? driverId,
      String? driverName,
      String? driverPhone,
      DateTime? pickedUpAt,
      int reassignmentCount = 0,
      List<Map<String, dynamic>> reassignmentHistory = const [],
    }) {
      return OrderModel(
        id: 'ord_reass_123',
        userId: 'cust_1',
        restaurantId: 'resto_1',
        restaurantName: 'Le Grill',
        status: status,
        totalAmount: 28.50,
        items: const [
          {'name': 'Colombo', 'quantity': 1, 'price': 15.0},
        ],
        createdAt: DateTime(2026, 12, 9, 12, 0),
        deliveryAddress: deliveryAddress,
        driverId: driverId,
        driverName: driverName,
        driverPhone: driverPhone,
        pickedUpAt: pickedUpAt,
        reassignmentCount: reassignmentCount,
        reassignmentHistory: reassignmentHistory,
      );
    }

    test('resolveStage and OrderModel getters handle all delivery states', () {
      final clickCollect = buildOrder(status: 2, deliveryAddress: 'À emporter');
      expect(clickCollect.isClickAndCollect, isTrue);
      expect(
        DeliveryReassignmentHelper.resolveStage(clickCollect),
        DeliveryReassignmentStage.notEligible,
      );

      expect(
        DeliveryReassignmentHelper.resolveStage(buildOrder(status: 1)),
        DeliveryReassignmentStage.notEligible,
      );
      expect(
        DeliveryReassignmentHelper.resolveStage(
          buildOrder(status: 3, driverId: 'drv_1', pickedUpAt: DateTime(2026, 12, 9, 12, 15)),
        ),
        DeliveryReassignmentStage.notEligible,
      );
      expect(
        DeliveryReassignmentHelper.resolveStage(buildOrder(status: 2)),
        DeliveryReassignmentStage.unassignedReady,
      );

      final assignedBefore = buildOrder(status: 2, driverId: 'drv_1', driverName: 'Marc');
      expect(assignedBefore.hasAssignedDriver, isTrue);
      expect(assignedBefore.isPickedUpByDriver, isFalse);
      expect(
        DeliveryReassignmentHelper.resolveStage(assignedBefore),
        DeliveryReassignmentStage.beforePickup,
      );

      final assignedAfter = buildOrder(
        status: 2,
        driverId: 'drv_1',
        driverName: 'Marc',
        pickedUpAt: DateTime(2026, 12, 9, 12, 15),
      );
      expect(assignedAfter.isPickedUpByDriver, isTrue);
      expect(
        DeliveryReassignmentHelper.resolveStage(assignedAfter),
        DeliveryReassignmentStage.afterPickup,
      );

      final serialized = assignedAfter.toMap();
      expect(serialized['pickedUpAt'], isA<Timestamp>());
    });

    test('buildReassignmentPayload before pickup supports returnToPool and directDriver', () {
      final order = buildOrder(
        status: 2,
        driverId: 'drv_1',
        driverName: 'Marc',
        driverPhone: '0696111111',
      );
      final ts = DateTime(2026, 12, 9, 12, 10);

      final poolPayload = DeliveryReassignmentHelper.buildReassignmentPayload(
        order: order,
        mode: DeliveryReassignmentMode.returnToPool,
        confirmedAfterPickupWarning: false,
        adminUid: 'admin_1',
        adminEmail: 'admin@openfood.fr',
        reason: 'Livreur bloqué',
        now: ts,
      );
      expect(poolPayload['driverId'], isNull);
      expect(poolPayload['livreurId'], isNull);
      expect(poolPayload['driverName'], isNull);
      expect(poolPayload['driverPhone'], isNull);
      expect(poolPayload['pickedUpAt'], isNull);
      expect(poolPayload['reassignmentCount'], 1);
      expect(poolPayload['lastReassignmentAfterPickup'], isFalse);
      expect(poolPayload['lastReassignmentReason'], 'Livreur bloqué');
      final history = poolPayload['reassignmentHistory'] as List<Map<String, dynamic>>;
      expect(history.length, 1);
      expect(history.first['mode'], 'pool');
      expect(history.first['previousDriverId'], 'drv_1');
      expect(history.first['afterPickup'], isFalse);

      final directPayload = DeliveryReassignmentHelper.buildReassignmentPayload(
        order: order,
        mode: DeliveryReassignmentMode.directDriver,
        confirmedAfterPickupWarning: false,
        adminUid: 'admin_1',
        newDriverId: 'drv_2',
        newDriverName: 'Lucie',
        newDriverPhone: '0696222222',
        now: ts,
      );
      expect(directPayload['driverId'], 'drv_2');
      expect(directPayload['livreurId'], 'drv_2');
      expect(directPayload['driverName'], 'Lucie');
      expect(directPayload['driverPhone'], '0696222222');
      expect(directPayload['pickedUpAt'], isNull);

      expect(
        () => DeliveryReassignmentHelper.buildReassignmentPayload(
          order: order,
          mode: DeliveryReassignmentMode.directDriver,
          confirmedAfterPickupWarning: false,
          adminUid: 'admin_1',
          newDriverId: 'drv_1',
        ),
        throwsArgumentError,
      );
    });

    test('buildReassignmentPayload after pickup enforces warning confirmation and reason', () {
      final pickupTime = DateTime(2026, 12, 9, 12, 15);
      final order = buildOrder(
        status: 2,
        driverId: 'drv_1',
        driverName: 'Marc',
        pickedUpAt: pickupTime,
        reassignmentCount: 1,
        reassignmentHistory: const [
          {'mode': 'pool', 'afterPickup': false},
        ],
      );

      expect(
        () => DeliveryReassignmentHelper.buildReassignmentPayload(
          order: order,
          mode: DeliveryReassignmentMode.returnToPool,
          confirmedAfterPickupWarning: false,
          adminUid: 'admin_1',
          reason: 'Panne scooter',
        ),
        throwsArgumentError,
      );

      expect(
        () => DeliveryReassignmentHelper.buildReassignmentPayload(
          order: order,
          mode: DeliveryReassignmentMode.returnToPool,
          confirmedAfterPickupWarning: true,
          adminUid: 'admin_1',
          reason: '   ',
        ),
        throwsArgumentError,
      );

      final payload = DeliveryReassignmentHelper.buildReassignmentPayload(
        order: order,
        mode: DeliveryReassignmentMode.directDriver,
        confirmedAfterPickupWarning: true,
        adminUid: 'admin_1',
        reason: 'Panne scooter - reprise colis confirmée',
        newDriverId: 'drv_3',
        newDriverName: 'Karim',
        newDriverPhone: '0696333333',
      );
      expect(payload['driverId'], 'drv_3');
      expect(payload['livreurId'], 'drv_3');
      expect(payload['pickedUpAt'], isNull);
      expect(payload['reassignmentCount'], 2);
      expect(payload['lastReassignmentAfterPickup'], isTrue);
      final history = payload['reassignmentHistory'] as List<Map<String, dynamic>>;
      expect(history.length, 2);
      expect(history.last['afterPickup'], isTrue);
      expect(history.last['previousPickedUpAt'], isA<Timestamp>());
      expect(history.last['newDriverId'], 'drv_3');
    });
  });

  group('ProductMenuOnly & ProductMenuHelper Tests', () {
    test('ProductModel menuOnly defaults to false and round-trips true cleanly', () {
      final legacy = ProductModel.fromJson({
        'id': 'p_legacy',
        'restaurantId': 'r1',
        'category': 'Burgers',
        'name': 'Classic',
        'priceHT': 10.0,
      });
      expect(legacy.menuOnly, isFalse);
      expect(legacy.toJson()['menuOnly'], isFalse);

      final menuOnlyProd = ProductModel.fromJson({
        'id': 'p_menu_only',
        'restaurantId': 'r1',
        'category': 'Burgers',
        'name': 'Menu Smash',
        'priceHT': 10.0,
        'vatRate': 2.1,
        'menuOnly': true,
        'menuConfigs': [
          {'menuTypeId': 'mt_classic', 'enabled': true, 'customMenuPriceTTC': 14.90},
        ],
      });
      expect(menuOnlyProd.menuOnly, isTrue);
      expect(menuOnlyProd.toJson()['menuOnly'], isTrue);
    });

    test('ProductMenuHelper resolves active choices, effective menuOnly, and display prices', () {
      final menuClassic = MenuTypeModel(
        id: 'mt_classic',
        name: 'Menu Classique',
        pricingMode: MenuPricingModes.fixedAmount,
        pricingValue: 3.50,
        roundingMode: MenuRoundingModes.none,
        isActive: true,
      );
      final menuXL = MenuTypeModel(
        id: 'mt_xl',
        name: 'Menu XL',
        pricingMode: MenuPricingModes.fixedAmount,
        pricingValue: 5.50,
        roundingMode: MenuRoundingModes.none,
        isActive: true,
      );
      final menuInactive = MenuTypeModel(
        id: 'mt_old',
        name: 'Ancien Menu',
        isActive: false,
      );

      final carteAllowed = ProductModel(
        id: 'p1',
        restaurantId: 'r1',
        category: 'Burgers',
        name: 'Burger',
        description: '',
        image: '',
        priceHT: 10.0,
        vatRate: 2.1,
        menuOnly: false,
        menuConfigs: const [
          ProductMenuOptionConfig(menuTypeId: 'mt_classic', enabled: true),
        ],
      );
      expect(
        ProductMenuHelper.isEffectivelyMenuOnly(carteAllowed, [menuClassic]),
        isFalse,
      );
      expect(
        ProductMenuHelper.resolveDisplayPriceTTC(carteAllowed, [menuClassic]),
        10.21,
      );

      final strictlyMenu = ProductModel(
        id: 'p2',
        restaurantId: 'r1',
        category: 'Burgers',
        name: 'Menu Double',
        description: '',
        image: '',
        priceHT: 10.0,
        vatRate: 2.1,
        menuOnly: true,
        menuConfigs: const [
          ProductMenuOptionConfig(menuTypeId: 'mt_classic', enabled: true, customMenuPriceTTC: 13.49),
          ProductMenuOptionConfig(menuTypeId: 'mt_xl', enabled: true, customMenuPriceTTC: 15.99),
          ProductMenuOptionConfig(menuTypeId: 'mt_old', enabled: true),
        ],
      );
      final activeChoices = ProductMenuHelper.resolveActiveMenuChoices(
        strictlyMenu,
        [menuClassic, menuXL, menuInactive],
      );
      expect(activeChoices.length, 2);
      expect(
        ProductMenuHelper.isEffectivelyMenuOnly(strictlyMenu, [menuClassic, menuXL]),
        isTrue,
      );
      // Returns lowest menu TTC among active choices
      expect(
        ProductMenuHelper.resolveDisplayPriceTTC(strictlyMenu, [menuClassic, menuXL]),
        13.49,
      );

      // Safety fallback when restaurant has no active matching menu types
      expect(
        ProductMenuHelper.isEffectivelyMenuOnly(strictlyMenu, [menuInactive]),
        isFalse,
      );
      expect(
        ProductMenuHelper.resolveDisplayPriceTTC(strictlyMenu, const []),
        13.49,
      );
    });
  });

  group('Live Opening Hours Refresh & Overnight Boundaries', () {
    test('OpeningHoursHelper transitions cleanly at opening and closing minute boundaries', () {
      final hours = <String, dynamic>{
        'friday': const DaySchedule(
          isOpen: true,
          open: '18:30',
          close: '22:30',
          hasSecondSlot: false,
        ).toJson(),
      };

      final beforeOpen = OpeningHoursHelper.getStatus(hours, now: DateTime(2026, 12, 11, 18, 29));
      expect(beforeOpen.isOpen, isFalse);
      expect(beforeOpen.detailStatus, 'Fermé · ouvre à 18h30');

      final atOpen = OpeningHoursHelper.getStatus(hours, now: DateTime(2026, 12, 11, 18, 30));
      expect(atOpen.isOpen, isTrue);
      expect(atOpen.detailStatus, 'Ouvert · ferme à 22h30');

      final justBeforeClose = OpeningHoursHelper.getStatus(hours, now: DateTime(2026, 12, 11, 22, 29));
      expect(justBeforeClose.isOpen, isTrue);

      final atClose = OpeningHoursHelper.getStatus(hours, now: DateTime(2026, 12, 11, 22, 30));
      expect(atClose.isOpen, isFalse);
    });

    test('OpeningHoursHelper parses nested Map<Object?, Object?> day maps safely', () {
      final rawDayMap = <Object?, Object?>{
        'isOpen': true,
        'open': '18:30',
        'close': '22:30',
        'hasSecondSlot': false,
      };
      final hours = <String, dynamic>{
        'friday': rawDayMap,
      };

      final status = OpeningHoursHelper.getStatus(hours, now: DateTime(2026, 12, 11, 19, 0));
      expect(status.isOpen, isTrue);
      expect(status.detailStatus, 'Ouvert · ferme à 22h30');
    });

    test('OpeningHoursHelper checks yesterday overnight continuation accurately', () {
      final fridayOvernightHours = <String, dynamic>{
        'friday': const DaySchedule(
          isOpen: true,
          open: '18:30',
          close: '02:00',
          hasSecondSlot: false,
        ).toJson(),
        'saturday': const DaySchedule(isOpen: false).toJson(),
      };

      final satEarlyOpen = OpeningHoursHelper.getStatus(
        fridayOvernightHours,
        now: DateTime(2026, 12, 12, 0, 30),
      );
      expect(satEarlyOpen.isOpen, isTrue);
      expect(satEarlyOpen.detailStatus, 'Ouvert · ferme à 02h00');

      final satAtClose = OpeningHoursHelper.getStatus(
        fridayOvernightHours,
        now: DateTime(2026, 12, 12, 2, 0),
      );
      expect(satAtClose.isOpen, isFalse);

      // Friday closed while Saturday is 18:30-02:00 -> Saturday 00:30 must stay closed
      final saturdayOnlyOvernight = <String, dynamic>{
        'friday': const DaySchedule(isOpen: false).toJson(),
        'saturday': const DaySchedule(
          isOpen: true,
          open: '18:30',
          close: '02:00',
          hasSecondSlot: false,
        ).toJson(),
      };
      final satMorningClosed = OpeningHoursHelper.getStatus(
        saturdayOnlyOvernight,
        now: DateTime(2026, 12, 12, 0, 30),
      );
      expect(satMorningClosed.isOpen, isFalse);
      expect(satMorningClosed.detailStatus, 'Fermé · ouvre à 18h30');
    });

    testWidgets('AppClockNotifier updates UI automatically when opening hour arrives', (tester) async {
      final clock = AppClockNotifier.testable(DateTime(2026, 12, 11, 18, 29));
      addTearDown(clock.dispose);
      final hours = <String, dynamic>{
        'friday': const DaySchedule(
          isOpen: true,
          open: '18:30',
          close: '22:30',
          hasSecondSlot: false,
        ).toJson(),
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<DateTime>(
              valueListenable: clock,
              builder: (context, now, _) {
                final status = OpeningHoursHelper.getStatus(hours, now: now);
                return Text(status.detailStatus);
              },
            ),
          ),
        ),
      );

      expect(find.text('Fermé · ouvre à 18h30'), findsOneWidget);

      clock.setNowForTest(DateTime(2026, 12, 11, 18, 30));
      await tester.pump();

      expect(find.text('Ouvert · ferme à 22h30'), findsOneWidget);
    });
  });

  group('AuthGate Role Resolution Tests', () {
    test('resolveRoleFromData handles livreur, whitespace/case, client, null and empty maps', () {
      expect(AuthGate.resolveRoleFromData({'role': 'livreur'}), UserRole.livreur);
      expect(AuthGate.resolveRoleFromData({'role': ' LIVREUR '}), UserRole.livreur);
      expect(AuthGate.resolveRoleFromData({'role': 'client'}), UserRole.client);
      expect(AuthGate.resolveRoleFromData(null), UserRole.client);
      expect(AuthGate.resolveRoleFromData(<String, dynamic>{}), UserRole.client);
    });
  });

  group('Map Tile Layer Optimization Tests', () {
    testWidgets('buildOpenFoodTileLayer defaults to OSM and switches to CARTO with API key', (tester) async {
      late dynamic defaultLight;
      late dynamic defaultDark;
      late dynamic cartoWithKeyLight;
      late dynamic cartoWithKeyDark;
      late dynamic cartoNoKeyDark;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              defaultLight = buildOpenFoodTileLayer(context, dark: false);
              defaultDark = buildOpenFoodTileLayer(context, dark: true);
              cartoWithKeyLight = buildOpenFoodTileLayer(
                context,
                dark: false,
                mapConfig: const MapConfigModel(
                  provider: MapTileProviderType.carto,
                  apiKey: 'my_key',
                ),
              );
              cartoWithKeyDark = buildOpenFoodTileLayer(
                context,
                dark: true,
                mapConfig: const MapConfigModel(
                  provider: MapTileProviderType.carto,
                  apiKey: 'my_key',
                ),
              );
              cartoNoKeyDark = buildOpenFoodTileLayer(
                context,
                dark: true,
                mapConfig: const MapConfigModel(
                  provider: MapTileProviderType.carto,
                  apiKey: '',
                ),
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(defaultLight.urlTemplate, MapConfigModel.osmUrlTemplate);
      expect(defaultDark.urlTemplate, MapConfigModel.osmUrlTemplate);
      expect(defaultLight.keepBuffer, 4);
      expect(defaultLight.panBuffer, 1);
      expect(defaultLight.tileProvider, isA<CachedTileProvider>());
      expect(defaultLight.tileProvider.headers['User-Agent'], MapConfigModel.defaultUserAgent);
      expect(defaultLight.tileBuilder, isNull);
      expect(defaultDark.tileBuilder, isNotNull);

      expect(
        cartoWithKeyLight.urlTemplate,
        'https://{s}.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}{r}.png?key=my_key',
      );
      expect(
        cartoWithKeyDark.urlTemplate,
        'https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}{r}.png?key=my_key',
      );
      expect(cartoWithKeyLight.subdomains, ['a', 'b', 'c', 'd']);
      expect(cartoWithKeyDark.tileBuilder, isNull);

      // Missing CARTO key falls back cleanly to OSM + dark color filter
      expect(cartoNoKeyDark.urlTemplate, MapConfigModel.osmUrlTemplate);
      expect(cartoNoKeyDark.tileBuilder, isNotNull);
    });
  });

  group('Manual Badges, Deduplication & Inventory Sync Tests', () {
    testWidgets('No automatic badges rendered when badgeText is empty', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  DishCard(
                    title: 'Burger Créole',
                    restaurant: 'Le Grill',
                    price: 12.50,
                    emoji: '',
                    isSponsored: true,
                    tonFavori: true,
                    peopleOrdered: '12',
                  ),
                  BestsellerCard(
                    title: 'Colombo de Poulet',
                    description: 'Riz et haricots rouges',
                    price: 14.00,
                    imageGradient: const [Color(0xFF071408), Color(0xFF1A4020)],
                    onAdd: () {},
                    onTap: () {},
                  ),
                  ProductTile(
                    title: 'Accras de Morue',
                    description: '6 pièces maison',
                    price: 6.50,
                    emoji: '',
                    imageGradient: const [Color(0xFF0A1A0D), Color(0xFF1A3A20)],
                    tag: 'POPULAIRE',
                    onTap: () {},
                    onAdd: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Burger Créole'), findsOneWidget);
      expect(find.text('Colombo de Poulet'), findsOneWidget);
      expect(find.text('Accras de Morue'), findsOneWidget);
      expect(find.text('POPULAIRE'), findsNothing);
      expect(find.text('Sponsorisé'), findsNothing);
      expect(find.text('Ton favori'), findsNothing);
      expect(find.text('12'), findsNothing);
    });

    testWidgets('Manual badgeText and color render on DishCard, BestsellerCard, and ProductTile', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  DishCard(
                    title: 'Burger Créole',
                    restaurant: 'Le Grill',
                    price: 12.50,
                    emoji: '',
                    badgeText: 'Épicé',
                    badgeColorHex: '#EF4444',
                  ),
                  BestsellerCard(
                    title: 'Colombo de Poulet',
                    description: 'Riz et haricots rouges',
                    price: 14.00,
                    imageGradient: const [Color(0xFF071408), Color(0xFF1A4020)],
                    badgeText: 'Fait maison',
                    badgeColorHex: '#F59E0B',
                    onAdd: () {},
                    onTap: () {},
                  ),
                  ProductTile(
                    title: 'Accras de Morue',
                    description: '6 pièces maison',
                    price: 6.50,
                    emoji: '',
                    imageGradient: const [Color(0xFF0A1A0D), Color(0xFF1A3A20)],
                    badgeText: 'Chef',
                    badgeColorHex: '#10B981',
                    onTap: () {},
                    onAdd: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Épicé'), findsOneWidget);
      expect(find.text('Fait maison'), findsOneWidget);
      expect(find.text('Chef'), findsOneWidget);
    });

    test('ProductBadgeHelper.deduplicateProducts removes standalone/menu duplicates', () {
      final standalone = ProductModel(
        id: 'p1',
        restaurantId: 'r1',
        name: 'Burger Royal',
        category: 'Burgers',
        description: '',
        image: '',
        priceHT: 10.0,
      );
      final menuVariant = ProductModel(
        id: 'p2',
        restaurantId: 'r1',
        name: 'Menu Burger Royal',
        category: 'Burgers',
        description: '',
        image: '',
        priceHT: 10.0,
        menuConfigs: const [ProductMenuOptionConfig(menuTypeId: 'm1', enabled: true)],
      );
      final otherRestoSameName = ProductModel(
        id: 'p3',
        restaurantId: 'r2',
        name: 'Burger Royal',
        category: 'Burgers',
        description: '',
        image: '',
        priceHT: 11.0,
      );
      final distinct = ProductModel(
        id: 'p4',
        restaurantId: 'r1',
        name: 'Tacos Poulet',
        category: 'Tacos',
        description: '',
        image: '',
        priceHT: 9.0,
      );

      final deduped = ProductBadgeHelper.deduplicateProducts([
        standalone,
        menuVariant,
        otherRestoSameName,
        distinct,
      ]);

      expect(deduped.length, 3);
      expect(deduped.map((p) => p.id), containsAll(['p2', 'p3', 'p4']));
      expect(deduped.map((p) => p.id), isNot(contains('p1')));
    });

    test('InventorySyncHelper handles accents, stale ID repair, direct product match & menu availability', () {
      expect(
        InventorySyncHelper.normalizeName('Coca-Cola® Zéro (33cl)'),
        InventorySyncHelper.normalizeName('coca cola® zero 33cl'),
      );
      expect(
        InventorySyncHelper.normalizeName('Frites / Patate Douce!'),
        InventorySyncHelper.normalizeName('frites patate douce'),
      );

      final groups = [
        ProductModifierGroup(
          id: 'g1',
          name: 'Boisson',
          minSelections: 1,
          maxSelections: 1,
          options: [
            ProductModifierOption(
              id: 'o1',
              name: 'Coca-Cola Zéro',
              linkedInventoryItemId: 'stale-old-id',
              isAvailable: true,
            ),
          ],
        ),
      ];

      final res = InventorySyncHelper.applyAvailabilityToGroups(
        groups,
        inventoryItemId: 'real-inv-id',
        inventoryItemName: 'coca cola zero',
        isAvailable: false,
      );
      expect(res.changed, isTrue);
      expect(res.updatedCount, 1);
      expect(res.groups.first.options.first.isAvailable, isFalse);
      expect(res.groups.first.options.first.linkedInventoryItemId, 'real-inv-id');

      final product = ProductModel(
        id: 'prod1',
        restaurantId: 'r1',
        name: 'Coca-Cola Zéro',
        category: 'Boissons',
        description: '',
        image: '',
        priceHT: 2.5,
      );
      expect(
        InventorySyncHelper.matchesProduct(
          product,
          inventoryItemId: 'real-inv-id',
          normalizedItemName: InventorySyncHelper.normalizeName('Coca Cola Zero'),
        ),
        isTrue,
      );

      final unavailableMenu = MenuTypeModel(
        id: 'm1',
        name: 'Menu Classique',
        contentGroups: res.groups,
      );
      expect(
        InventorySyncHelper.menuTypeHasAvailableRequiredChoices(unavailableMenu),
        isFalse,
      );
      final availableMenu = MenuTypeModel(
        id: 'm2',
        name: 'Menu Dispo',
        contentGroups: [
          ProductModifierGroup(
            id: 'g2',
            name: 'Accompagnement',
            minSelections: 1,
            maxSelections: 1,
            options: [
              ProductModifierOption(id: 'o2', name: 'Frites', isAvailable: true),
            ],
          ),
        ],
      );
      expect(
        InventorySyncHelper.menuTypeHasAvailableRequiredChoices(availableMenu),
        isTrue,
      );
    });
  });

  group('LegalViewerScreen Dynamic Config Tests', () {
    testWidgets('renders custom CGU, warning section, subscriptions and Mentions tab', (tester) async {
      final customConfig = LegalDocumentsConfig(
        version: '2.0',
        updatedAt: DateTime(2026, 12, 22),
        cguHeaderTitle: 'CGU Personnalisées 2026',
        cguSections: const [
          LegalSectionItem(
            id: 'c1',
            title: 'Article Alerte',
            content: 'Règle importante dynamique.',
            isWarning: true,
          ),
        ],
        refundHeaderTitle: 'Remboursements Custom',
        refundSections: const [
          LegalSectionItem(
            id: 'r1',
            title: 'Délai 48h',
            content: 'Sous 48 heures.',
          ),
        ],
        subscriptionsHeaderTitle: 'Nos Formules Custom',
        subscriptionPlans: const [
          LegalSubscriptionPlanItem(
            id: 'p1',
            title: 'OpenFood TEST',
            price: '4,99 €',
            periodLabel: '/mois',
            accentColorHex: '#22C55E',
            isPopular: true,
            features: ['Avantage test'],
          ),
        ],
        subscriptionsNote: 'Note abonnement test',
        mentionsHeaderTitle: 'Mentions Custom',
        mentionsSections: const [
          LegalSectionItem(
            id: 'm1',
            title: 'DPO Contact',
            content: 'dpo@openfood.fr',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LegalViewerScreen(
            initialTabIndex: 0,
            overrideConfig: customConfig,
          ),
        ),
      );

      expect(find.text('CGU Personnalisées 2026'), findsOneWidget);
      expect(find.text('Version 2.0 • Mis à jour le 22/12/2026'), findsOneWidget);
      expect(find.text('Article Alerte'), findsOneWidget);
      expect(find.text('Règle importante dynamique.'), findsOneWidget);

      await tester.tap(find.text('Mentions & RGPD'));
      await tester.pumpAndSettle();
      expect(find.text('Mentions Custom'), findsOneWidget);
      expect(find.text('DPO Contact'), findsOneWidget);
      expect(find.text('dpo@openfood.fr'), findsOneWidget);
      expect(find.text('Cooking Data (EIRL)'), findsOneWidget);
    });
  });

  group('Referral Program Tests', () {
    testWidgets('ReferralScreen renders configurable amounts, code, voucher and referees', (tester) async {
      final summary = ReferralUserSummary(
        config: const ReferralConfigModel(
          isEnabled: true,
          minPurchaseAmount: 20.0,
          rewardVoucherAmount: 5.0,
        ),
        referralCode: 'OF-LUC9Z4',
        myReferralsAsReferrer: [
          ReferralRecordModel(
            id: 'u2',
            referrerUid: 'u1',
            referralCode: 'OF-LUC9Z4',
            refereeUid: 'u2',
            refereeName: 'Sonia Martin',
            status: 'rewarded',
            minPurchaseAmount: 20.0,
            rewardVoucherAmount: 5.0,
            referrerPromoCode: 'PARRAIN-XYZ123',
            createdAt: DateTime(2026, 12, 20),
          ),
        ],
        myVouchers: [
          ReferralVoucherItem(
            promoId: 'ref_u2_referrer',
            code: 'PARRAIN-XYZ123',
            value: 5.0,
            expirationDate: DateTime(2027, 3, 20),
          ),
        ],
      );

      tester.view.physicalSize = const Size(1000, 2200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: ReferralScreen(overrideSummary: summary),
        ),
      );

      expect(find.text('Gagnez 5,00 € par ami parrainé !'), findsOneWidget);
      expect(find.textContaining('20,00 €'), findsWidgets);
      expect(find.text('OF-LUC9Z4'), findsOneWidget);
      expect(find.text('PARRAIN-XYZ123'), findsOneWidget);
      expect(find.text('-5,00 €'), findsOneWidget);
      expect(find.text('Disponible'), findsOneWidget);
      expect(find.text('Sonia Martin'), findsOneWidget);
      expect(find.text('Validé • +5,00 €'), findsOneWidget);
    });
  });

  group('BannerCard showCta Tests', () {
    testWidgets('shows CTA button when showCta is true and hides it when false', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: BannerCard(
              emoji: '🔥',
              title: 'Promo Flash',
              subtitle: 'Offre limitée',
              tagText: 'NOUVEAU',
              chipText: '-20%',
              gradientColors: [Color(0xFF1E8B3A), Color(0xFF104A1F)],
              ctaText: 'Découvrir',
              showCta: true,
            ),
          ),
        ),
      );
      expect(find.text('Découvrir'), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: BannerCard(
              emoji: '🔥',
              title: 'Promo Flash',
              subtitle: 'Offre limitée',
              tagText: 'NOUVEAU',
              chipText: '-20%',
              gradientColors: [Color(0xFF1E8B3A), Color(0xFF104A1F)],
              ctaText: 'Découvrir',
              showCta: false,
            ),
          ),
        ),
      );
      expect(find.text('Découvrir'), findsNothing);
    });

    testWidgets('reserveTopLeftBackButton clears top back button without overflow', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 390,
              height: 224,
              child: BannerCard(
                emoji: '',
                title: "C'est Carnaval",
                subtitle: 'Avant ou après le vidé, le poulet se partage.',
                tagText: 'Carnaval',
                chipText: '',
                gradientColors: [Color(0xFF2B0A0A), Color(0xFF0D0404)],
                ctaText: 'Découvrir',
                reserveTopLeftBackButton: true,
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Carnaval'), findsOneWidget);
      expect(find.text("C'est Carnaval"), findsOneWidget);
      expect(find.text('Découvrir'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Carnaval')).dy, greaterThanOrEqualTo(54.0));
    });
  });
}
