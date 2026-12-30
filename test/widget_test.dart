import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:bhuse_machinary/main.dart';

Future<void> _pumpAppAndLoadCatalog(WidgetTester tester) async {
  await tester.pumpWidget(const MyApp());
  for (int i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      break;
    }
  }
  await tester.pumpAndSettle();
}

Future<void> _scrollAndTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('loads all 603 CSV records, 7 categories, zero prices, and blank MOQs safely', () async {
    final products = await ProductCatalogLoader.loadFromAssetBundle();
    expect(products.length, 603);

    final categories = ProductCatalogLoader.buildCategories(products);
    expect(categories.length, 7);

    final countsByCategory = {
      for (final category in categories) category.name: category.itemCount,
    };
    expect(countsByCategory, {
      'Brush Cutter Spare Parts': 289,
      'Chainsaw Wood Cutter Spare Parts': 104,
      'Earth Auger Spare Parts': 85,
      'Dairy & Milking Machine Spare Parts': 45,
      'Battery Sprayer Spare Parts': 36,
      'Mini Power Weeder Spare Parts': 35,
      'IPM & Pest Control (PADCORP)': 9,
    });

    // All 603 products have image paths resolved under assets/data/products/
    expect(
      products.every(
        (p) =>
            p.imagePath != null &&
            p.imagePath!.startsWith('assets/data/products/'),
      ),
      isTrue,
    );

    // Zero-price product (EA18) is marked unavailable, never free
    final zeroPriceProduct = products.firstWhere((p) => p.skuId == 'EA18');
    expect(zeroPriceProduct.hasValidCustomerPrice, isFalse);
    expect(zeroPriceProduct.price, isNull);

    // Blank MOQ (BM001) and non-numeric MOQ (BC76) stay null, never converted to 1
    final blankMoqProduct = products.firstWhere((p) => p.skuId == 'BM001');
    expect(blankMoqProduct.moq, isNull);
    expect(
      blankMoqProduct.imagePath,
      'assets/data/products/dairy_milking/cow_tools_pulsator.png',
    );

    final newMoqProduct = products.firstWhere((p) => p.skuId == 'BC76');
    expect(newMoqProduct.moq, isNull);

    // Real CSV products do not invent dealer pricing
    expect(blankMoqProduct.hasValidDealerPricing, isFalse);
  });

  testWidgets('renders real product images, enforces zero-price guard, and updates SKU cart/wishlist', (WidgetTester tester) async {
    await _pumpAppAndLoadCatalog(tester);

    // Categories loaded (scroll slightly to bring catalogue header into view)
    expect(find.text('Brush Cutter Spare Parts'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(find.text('603 items'), findsOneWidget);

    // Search for BM001 and verify card + image asset + add to cart + wishlist
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 200));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'BM001');
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -220));
    await tester.pumpAndSettle();

    expect(find.text('Cow Tools Pulsator'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/data/products/dairy_milking/cow_tools_pulsator.png',
      ),
      findsOneWidget,
    );

    // Add BM001 to wishlist & cart
    await _scrollAndTap(tester, find.byIcon(Icons.favorite_border_rounded).first);
    await _scrollAndTap(tester, find.byIcon(Icons.add_shopping_cart_rounded).first);

    // Open Product Details for BM001 and confirm image asset is shown
    await _scrollAndTap(tester, find.text('Cow Tools Pulsator'));
    expect(find.text('Product Details'), findsOneWidget);
    expect(find.text('MOQ'), findsOneWidget);
    expect(find.text('Not specified'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/data/products/dairy_milking/cow_tools_pulsator.png',
      ),
      findsOneWidget,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Verify Cart tab shows BM001
    await tester.tap(find.text('Cart'));
    await tester.pumpAndSettle();
    expect(find.text('My Cart (1)'), findsOneWidget);
    expect(find.text('Cow Tools Pulsator'), findsOneWidget);

    // Verify Wishlist tab shows BM001
    await tester.tap(find.text('Wishlist'));
    await tester.pumpAndSettle();
    expect(find.text('Cow Tools Pulsator'), findsOneWidget);

    // Return Home and search zero-price SKU EA18
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'EA18');
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -220));
    await tester.pumpAndSettle();

    expect(find.text('Price unavailable'), findsOneWidget);
    expect(find.byIcon(Icons.block_rounded), findsOneWidget);

    // Tapping EA18 details disables Add to Cart
    await _scrollAndTap(tester, find.text('Top Cover Plastic 63cc/68cc'));
    expect(
      find.text('Price unavailable — this product cannot be added to cart.'),
      findsOneWidget,
    );
    expect(find.text('Add to Cart'), findsNothing);
  });

  testWidgets('preserves pending and approved dealer restrictions', (WidgetTester tester) async {
    await _pumpAppAndLoadCatalog(tester);

    // Navigate to Account -> Dealer Login -> Pending Dealer
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    await _scrollAndTap(tester, find.text('Dealer Login'));
    await _scrollAndTap(tester, find.text('Fill Pending Dealer'));
    await _scrollAndTap(tester, find.text('Login as Dealer'));

    // Pending dealer cannot order wholesale in Home or Cart
    expect(find.text('Pending Approval'), findsOneWidget);
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('Dealer Verification Pending'), findsOneWidget);

    // Approve dealer via demo admin button
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    await _scrollAndTap(tester, find.text('Demo Admin: Approve Dealer Now'));
    expect(find.text('Wholesale Ordering Unlocked'), findsOneWidget);
    expect(
      find.text('Demo: Revert to Pending Approval'),
      findsOneWidget,
    );

    // Approved dealer sees unavailable dealer pricing notice rather than invented demo prices
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Dealer Wholesale Pricing Pending Data'),
      findsOneWidget,
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -260));
    await tester.pumpAndSettle();
    expect(find.text('Dealer pricing unavailable'), findsWidgets);
  });
}
