import 'package:csv/csv.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const MyApp());
}

/// Brand color palette for Bhuse Machinary.
class AppColors {
  static const Color navyBlue = Color(0xFF172B45);
  static const Color navyDark = Color(0xFF0F1E31);
  static const Color gold = Color(0xFFDDAA48);
  static const Color goldSoft = Color(0xFFFBF3E2);
  static const Color white = Color(0xFFFFFFFF);
  static const Color lightGrey = Color(0xFFF4F6F9);
  static const Color borderGrey = Color(0xFFE2E8F0);
  static const Color mutedText = Color(0xFF64748B);
  static const Color successGreen = Color(0xFF15803D);
  static const Color warningAmber = Color(0xFFB45309);
  static const Color warningBg = Color(0xFFFEF3C7);
  static const Color errorRed = Color(0xFFB91C1C);
  static const Color errorBg = Color(0xFFFEF2F2);
}

/// Only two account roles are supported in Bhuse Machinary: Customer and Dealer.
enum AccountRole { customer, dealer }

/// Admin verification status for Dealer accounts.
enum DealerApprovalStatus { pending, approved, rejected }

/// Root widget for the Bhuse Machinary app.
class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.navyBlue,
      primary: AppColors.navyBlue,
      secondary: AppColors.gold,
      surface: AppColors.white,
    );

    return MaterialApp(
      title: 'Bhuse Machinary',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colorScheme,
        scaffoldBackgroundColor: AppColors.lightGrey,
        appBarTheme: const AppBarTheme(
          backgroundColor: AppColors.white,
          foregroundColor: AppColors.navyBlue,
          elevation: 0,
          scrolledUnderElevation: 1,
          surfaceTintColor: AppColors.white,
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: AppColors.white,
          indicatorColor: AppColors.goldSoft,
          surfaceTintColor: AppColors.white,
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            final isSelected = states.contains(WidgetState.selected);
            return TextStyle(
              fontSize: 12,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              color: isSelected ? AppColors.navyBlue : AppColors.mutedText,
            );
          }),
          iconTheme: WidgetStateProperty.resolveWith((states) {
            final isSelected = states.contains(WidgetState.selected);
            return IconThemeData(
              color: isSelected ? AppColors.navyBlue : AppColors.mutedText,
            );
          }),
        ),
      ),
      home: const MainShell(),
    );
  }
}

/// Simple model for a product category.
class ProductCategory {
  const ProductCategory({
    required this.name,
    required this.icon,
    required this.itemCount,
  });

  final String name;
  final IconData icon;
  final int itemCount;
}

/// Product model backed by the BM Group CSV catalogue (`assets/data/products.csv`).
///
/// Missing/zero prices are kept as `null` (`Price unavailable`), blank or invalid
/// MOQ values are kept as `null` (unknown), and dealer wholesale fields remain
/// `null` until genuine dealer pricing and pack sizes are supplied.
class Product {
  const Product({
    required this.skuId,
    required this.name,
    required this.category,
    required this.subcategory,
    required this.price,
    required this.mrp,
    required this.unit,
    required this.moq,
    required this.gstNote,
    required this.imagePath,
    required this.sourceCatalog,
    required this.notes,
    this.dealerPackPrice,
    this.dealerPackSize,
    this.dealerPackUnit,
    this.dealerMinPacks,
  });

  final String skuId;
  final String name;
  final String category;
  final String subcategory;
  final double? price;
  final double? mrp;
  final String unit;
  final int? moq;
  final String gstNote;
  final String? imagePath;
  final String sourceCatalog;
  final String notes;

  // Optional genuine dealer wholesale fields (null until supplied).
  final double? dealerPackPrice;
  final int? dealerPackSize;
  final String? dealerPackUnit;
  final int? dealerMinPacks;

  String get id => skuId;
  bool get hasValidCustomerPrice => price != null && price! > 0;
  bool get hasValidMrp => mrp != null && mrp! > 0;
  bool get hasValidDealerPricing =>
      dealerPackPrice != null &&
      dealerPackPrice! > 0 &&
      dealerPackSize != null &&
      dealerPackSize! > 0 &&
      dealerPackUnit != null &&
      dealerPackUnit!.isNotEmpty;

  String get dealerPackSummary => hasValidDealerPricing
      ? '$dealerPackSize pcs / $dealerPackUnit'
      : 'Pack info unavailable';
}

/// Loads and parses the BM Group CSV product catalogue safely.
class ProductCatalogLoader {
  static const String assetPath = 'assets/data/products.csv';
  static const String imageBasePath = 'assets/data/products/';

  static Future<List<Product>> loadFromAssetBundle() async {
    final csvContent = await rootBundle.loadString(assetPath);
    return parseCsv(csvContent);
  }

  /// Parses CSV rows using the `csv` package, skipping invalid rows without crashing.
  static List<Product> parseCsv(String csvContent) {
    final trimmedContent = csvContent.trim();
    if (trimmedContent.isEmpty) {
      return const [];
    }

    final rows = Csv(
      fieldDelimiter: ',',
      autoDetect: false,
      dynamicTyping: false,
      skipEmptyLines: true,
    ).decode(trimmedContent);

    if (rows.length <= 1) {
      return const [];
    }

    final headerRow = rows.first;
    final headerIndex = <String, int>{};
    for (int i = 0; i < headerRow.length; i++) {
      final key = headerRow[i].toString().trim().toLowerCase();
      if (key.isNotEmpty) {
        headerIndex[key] = i;
      }
    }

    if (!headerIndex.containsKey('sku_id') || !headerIndex.containsKey('name')) {
      throw const FormatException('CSV is missing required sku_id or name headers.');
    }

    String readCell(List<dynamic> row, String column) {
      final idx = headerIndex[column];
      if (idx == null || idx < 0 || idx >= row.length) return '';
      return row[idx].toString().trim();
    }

    final products = <Product>[];
    final seenSkus = <String>{};

    for (int rowIndex = 1; rowIndex < rows.length; rowIndex++) {
      final row = rows[rowIndex];
      if (row.isEmpty) continue;

      final skuId = readCell(row, 'sku_id');
      final name = readCell(row, 'name');
      if (skuId.isEmpty || name.isEmpty || !seenSkus.add(skuId)) {
        continue;
      }

      final rawCategory = readCell(row, 'category');
      final category = rawCategory.isEmpty ? 'Uncategorized' : rawCategory;
      final subcategory = readCell(row, 'subcategory');
      final price = _parsePositiveDouble(readCell(row, 'price'));
      final mrp = _parsePositiveDouble(readCell(row, 'mrp'));
      final unit = readCell(row, 'unit');
      final moq = _parsePositiveInt(readCell(row, 'moq'));
      final gstNote = readCell(row, 'gst_note');
      final rawImage = readCell(row, 'image');
      final imagePath = _resolveImageAssetPath(rawImage);
      final sourceCatalog = readCell(row, 'source_catalog');
      final notes = readCell(row, 'notes');

      products.add(
        Product(
          skuId: skuId,
          name: name,
          category: category,
          subcategory: subcategory,
          price: price,
          mrp: mrp,
          unit: unit,
          moq: moq,
          gstNote: gstNote,
          imagePath: imagePath,
          sourceCatalog: sourceCatalog,
          notes: notes,
        ),
      );
    }

    return products;
  }

  /// Generates dynamic categories and counts from loaded products.
  static List<ProductCategory> buildCategories(List<Product> products) {
    final counts = <String, int>{};
    for (final product in products) {
      counts[product.category] = (counts[product.category] ?? 0) + 1;
    }

    final categories = counts.entries
        .map(
          (entry) => ProductCategory(
            name: entry.key,
            icon: iconForCategory(entry.key),
            itemCount: entry.value,
          ),
        )
        .toList();

    categories.sort((a, b) => b.itemCount.compareTo(a.itemCount));
    return categories;
  }

  static IconData iconForCategory(String category) {
    final lower = category.toLowerCase();
    if (lower.contains('brush cutter')) {
      return Icons.grass_rounded;
    }
    if (lower.contains('chainsaw')) {
      return Icons.carpenter_rounded;
    }
    if (lower.contains('earth auger')) {
      return Icons.construction_rounded;
    }
    if (lower.contains('dairy') || lower.contains('milking')) {
      return Icons.water_drop_rounded;
    }
    if (lower.contains('battery sprayer')) {
      return Icons.battery_charging_full_rounded;
    }
    if (lower.contains('weeder')) {
      return Icons.agriculture_rounded;
    }
    if (lower.contains('pest') || lower.contains('ipm')) {
      return Icons.pest_control_rounded;
    }
    return Icons.precision_manufacturing_rounded;
  }

  static double? _parsePositiveDouble(String raw) {
    if (raw.isEmpty) return null;
    final parsed = double.tryParse(raw);
    if (parsed == null || parsed <= 0) return null;
    return parsed;
  }

  static int? _parsePositiveInt(String raw) {
    if (raw.isEmpty) return null;
    final parsed = double.tryParse(raw);
    if (parsed == null || parsed <= 0) return null;
    return parsed.round();
  }

  static String? _resolveImageAssetPath(String rawImage) {
    if (rawImage.isEmpty) return null;
    final normalized = rawImage.startsWith('/') ? rawImage.substring(1) : rawImage;
    if (normalized.startsWith(imageBasePath)) return normalized;
    return '$imageBasePath$normalized';
  }
}

/// Local demo account model supporting Customer and Dealer roles.
class DemoAccount {
  const DemoAccount({
    required this.fullName,
    required this.email,
    required this.phoneNumber,
    required this.password,
    required this.role,
    this.businessName,
    this.approvalStatus = DealerApprovalStatus.approved,
  });

  final String fullName;
  final String email;
  final String phoneNumber;
  final String password;
  final AccountRole role;
  final String? businessName;
  final DealerApprovalStatus approvalStatus;

  bool get isDealer => role == AccountRole.dealer;
  bool get isApprovedDealer =>
      isDealer && approvalStatus == DealerApprovalStatus.approved;

  DemoAccount copyWith({DealerApprovalStatus? approvalStatus}) {
    return DemoAccount(
      fullName: fullName,
      email: email,
      phoneNumber: phoneNumber,
      password: password,
      role: role,
      businessName: businessName,
      approvalStatus: approvalStatus ?? this.approvalStatus,
    );
  }
}

/// Main navigation shell holding the 5 bottom tabs and Customer/Dealer state.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _selectedTabIndex = 0;
  String? _selectedCategory;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _wishlistIds = {};

  // Loaded CSV catalogue state.
  List<Product> _products = [];
  Map<String, Product> _productBySku = {};
  List<ProductCategory> _categories = [];
  bool _isCatalogLoading = true;
  String? _catalogLoadError;

  // Separate carts enforce retail piece rules vs. dealer pack-only rules.
  final Map<String, int> _customerCartPieces = {};
  final Map<String, int> _dealerCartPacks = {};

  // Local demo accounts stored in memory only (no backend/Firebase).
  final List<DemoAccount> _registeredAccounts = [
    const DemoAccount(
      fullName: 'Aarav Bhuse',
      email: 'customer@bhusemachinary.com',
      phoneNumber: '9876543210',
      password: 'demo1234',
      role: AccountRole.customer,
    ),
    const DemoAccount(
      fullName: 'Vikram Patil',
      businessName: 'Shree Ganesh Hardware & Tools',
      email: 'dealer@bhusemachinary.com',
      phoneNumber: '9822001122',
      password: 'dealer1234',
      role: AccountRole.dealer,
      approvalStatus: DealerApprovalStatus.approved,
    ),
    const DemoAccount(
      fullName: 'Suresh Deshmukh',
      businessName: 'Mahalaxmi Engineering Supplies',
      email: 'pending@bhusemachinary.com',
      phoneNumber: '9811223344',
      password: 'pending123',
      role: AccountRole.dealer,
      approvalStatus: DealerApprovalStatus.pending,
    ),
  ];
  DemoAccount? _currentAccount;

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  Future<void> _loadCatalog() async {
    setState(() {
      _isCatalogLoading = true;
      _catalogLoadError = null;
    });

    try {
      final loaded = await ProductCatalogLoader.loadFromAssetBundle();
      if (!mounted) return;
      final bySku = <String, Product>{
        for (final product in loaded) product.skuId: product,
      };
      final categories = ProductCatalogLoader.buildCategories(loaded);

      setState(() {
        _products = loaded;
        _productBySku = bySku;
        _categories = categories;
        _isCatalogLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isCatalogLoading = false;
        _catalogLoadError = 'Unable to load product catalogue: $error';
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Product? _findProductBySku(String skuId) => _productBySku[skuId];

  bool get _isDealerLoggedIn => _currentAccount?.isDealer ?? false;

  bool get _isApprovedDealer => _currentAccount?.isApprovedDealer ?? false;

  bool get _isPendingDealer =>
      _isDealerLoggedIn && !_isApprovedDealer;

  Map<String, int> get _activeCartMap =>
      _isApprovedDealer ? _dealerCartPacks : _customerCartPieces;

  int get _activeCartBadgeCount {
    if (_isPendingDealer) return 0;
    return _activeCartMap.values.fold(0, (sum, qty) => sum + qty);
  }

  int get _visibleWishlistCount => _wishlistIds
      .where((skuId) => _productBySku.containsKey(skuId))
      .length;

  void _toggleWishlist(Product product) {
    setState(() {
      if (_wishlistIds.contains(product.skuId)) {
        _wishlistIds.remove(product.skuId);
      } else {
        _wishlistIds.add(product.skuId);
      }
    });
  }

  void _addToCart(Product product, {int? quantity}) {
    if (_isPendingDealer) {
      _showStatusSnackBar(
        'Wholesale ordering unlocks after admin approves your dealer account.',
      );
      return;
    }

    if (_isApprovedDealer) {
      if (!product.hasValidDealerPricing) {
        _showStatusSnackBar(
          'Dealer pricing and pack size are not yet available for ${product.name}.',
        );
        return;
      }

      final int minPacks = product.dealerMinPacks ?? 1;
      final int packsToAdd = quantity ?? minPacks;
      if (packsToAdd < minPacks) {
        _showStatusSnackBar(
          'Minimum order is $minPacks ${product.dealerPackUnit}(s).',
        );
        return;
      }

      setState(() {
        _dealerCartPacks[product.skuId] =
            (_dealerCartPacks[product.skuId] ?? 0) + packsToAdd;
      });

      final totalPieces = packsToAdd * product.dealerPackSize!;
      _showCartAddedSnackBar(
        'Added $packsToAdd ${product.dealerPackUnit}(s) ($totalPieces pcs) of ${product.name}',
      );
      return;
    }

    // Retail Customer / Guest mode: require valid positive price.
    if (!product.hasValidCustomerPrice) {
      _showStatusSnackBar('Price unavailable — this product cannot be purchased yet.');
      return;
    }

    final int piecesToAdd = quantity ?? 1;
    if (piecesToAdd <= 0) return;

    setState(() {
      _customerCartPieces[product.skuId] =
          (_customerCartPieces[product.skuId] ?? 0) + piecesToAdd;
    });

    final message = piecesToAdd == 1
        ? '${product.name} added to cart'
        : 'Added $piecesToAdd × ${product.name} to cart';
    _showCartAddedSnackBar(message);
  }

  void _showCartAddedSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: AppColors.navyBlue,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
          action: SnackBarAction(
            label: 'View Cart',
            textColor: AppColors.gold,
            onPressed: () {
              if (!mounted) return;
              Navigator.of(context).popUntil((route) => route.isFirst);
              setState(() => _selectedTabIndex = 2);
            },
          ),
        ),
      );
  }

  void _updateCartQuantity(Product product, int delta) {
    if (_isPendingDealer) return;

    setState(() {
      if (_isApprovedDealer) {
        if (!product.hasValidDealerPricing) return;
        final current = _dealerCartPacks[product.skuId] ?? 0;
        final next = current + delta;
        final minPacks = product.dealerMinPacks ?? 1;
        if (next < minPacks) {
          return;
        }
        _dealerCartPacks[product.skuId] = next;
      } else {
        final nextQty = (_customerCartPieces[product.skuId] ?? 0) + delta;
        if (nextQty <= 0) {
          _customerCartPieces.remove(product.skuId);
        } else {
          _customerCartPieces[product.skuId] = nextQty;
        }
      }
    });
  }

  void _removeFromCart(Product product) {
    setState(() {
      if (_isApprovedDealer) {
        _dealerCartPacks.remove(product.skuId);
      } else {
        _customerCartPieces.remove(product.skuId);
      }
    });
    _showStatusSnackBar('${product.name} removed from cart');
  }

  void _clearCart() {
    setState(() {
      if (_isApprovedDealer) {
        _dealerCartPacks.clear();
      } else {
        _customerCartPieces.clear();
      }
    });
  }

  /// Authenticates a Customer or Dealer account locally.
  String? _loginAccount({
    required AccountRole selectedRole,
    required String identifier,
    required String password,
  }) {
    final trimmed = identifier.trim();
    final lowerEmail = trimmed.toLowerCase();
    final normalizedPhone = _normalizePhone(trimmed);

    DemoAccount? matched;
    for (final account in _registeredAccounts) {
      final matchesEmail = account.email.toLowerCase() == lowerEmail;
      final matchesPhone =
          normalizedPhone.isNotEmpty && account.phoneNumber == normalizedPhone;
      if (matchesEmail || matchesPhone) {
        matched = account;
        break;
      }
    }

    if (matched == null) {
      return 'No account found. Try a Demo account or tap Create Account.';
    }
    if (matched.role != selectedRole) {
      final expectedLabel =
          matched.role == AccountRole.dealer ? 'Dealer Login' : 'Customer Login';
      return 'This account is registered under $expectedLabel. Switch login type above.';
    }
    if (matched.password != password) {
      return 'Incorrect password. Please try again.';
    }

    setState(() {
      _currentAccount = matched;
      _selectedCategory = null;
    });

    if (matched.isDealer && !matched.isApprovedDealer) {
      _showStatusSnackBar(
        'Signed in as Dealer (Pending Admin Approval).',
      );
    } else {
      _showStatusSnackBar('Welcome back, ${matched.fullName}!');
    }
    return null;
  }

  /// Registers a new Customer (active immediately) or Dealer (starts pending approval).
  String? _registerAccount({
    required AccountRole role,
    required String fullName,
    required String phoneNumber,
    required String email,
    required String password,
    String? businessName,
  }) {
    final cleanName = fullName.trim();
    final cleanEmail = email.trim().toLowerCase();
    final cleanPhone = _normalizePhone(phoneNumber);
    final cleanBusiness = businessName?.trim();

    final alreadyExists = _registeredAccounts.any(
      (account) =>
          account.email.toLowerCase() == cleanEmail ||
          account.phoneNumber == cleanPhone,
    );

    if (alreadyExists) {
      return 'An account with this email or mobile number already exists.';
    }

    final newAccount = DemoAccount(
      fullName: cleanName,
      email: cleanEmail,
      phoneNumber: cleanPhone,
      password: password,
      role: role,
      businessName:
          role == AccountRole.dealer && cleanBusiness != null && cleanBusiness.isNotEmpty
              ? cleanBusiness
              : null,
      approvalStatus: role == AccountRole.dealer
          ? DealerApprovalStatus.pending
          : DealerApprovalStatus.approved,
    );

    setState(() {
      _registeredAccounts.add(newAccount);
      _currentAccount = newAccount;
      _selectedCategory = null;
    });

    if (role == AccountRole.dealer) {
      _showStatusSnackBar(
        'Dealer account registered! Awaiting admin approval for wholesale access.',
      );
    } else {
      _showStatusSnackBar('Customer account created! Welcome, ${newAccount.fullName}.');
    }
    return null;
  }

  /// Local demo helper to simulate an admin approving/unapproving a dealer.
  void _toggleDemoDealerApproval() {
    final account = _currentAccount;
    if (account == null || !account.isDealer) return;

    final nextStatus = account.isApprovedDealer
        ? DealerApprovalStatus.pending
        : DealerApprovalStatus.approved;
    final updated = account.copyWith(approvalStatus: nextStatus);

    setState(() {
      final index = _registeredAccounts.indexWhere(
        (item) => item.email == account.email,
      );
      if (index != -1) {
        _registeredAccounts[index] = updated;
      }
      _currentAccount = updated;
    });

    _showStatusSnackBar(
      nextStatus == DealerApprovalStatus.approved
          ? 'Demo Admin: Dealer approved! Wholesale catalog & packs unlocked.'
          : 'Demo Admin: Dealer set back to Pending Approval.',
    );
  }

  void _logoutAccount() {
    setState(() {
      _currentAccount = null;
      _selectedCategory = null;
    });
    _showStatusSnackBar('You have been logged out.');
  }

  void _showStatusSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: AppColors.navyBlue,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  void _selectCategory(String? category) {
    setState(() {
      _selectedCategory = _selectedCategory == category ? null : category;
    });
  }

  void _openProductDetails(Product product) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => ProductDetailsScreen(
          product: product,
          isApprovedDealer: _isApprovedDealer,
          isPendingDealer: _isPendingDealer,
          initiallyWishlisted: _wishlistIds.contains(product.id),
          onToggleWishlist: () => _toggleWishlist(product),
          onAddToCart: (quantity) => _addToCart(product, quantity: quantity),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _HomeScreen(
        products: _products,
        categories: _categories,
        isCatalogLoading: _isCatalogLoading,
        catalogLoadError: _catalogLoadError,
        onRetryLoadCatalog: _loadCatalog,
        searchController: _searchController,
        searchQuery: _searchQuery,
        selectedCategory: _selectedCategory,
        wishlistIds: _wishlistIds,
        currentAccount: _currentAccount,
        isApprovedDealer: _isApprovedDealer,
        isPendingDealer: _isPendingDealer,
        onSearchChanged: (value) => setState(() => _searchQuery = value),
        onClearSearch: () {
          _searchController.clear();
          setState(() => _searchQuery = '');
        },
        onSelectCategory: _selectCategory,
        onToggleWishlist: _toggleWishlist,
        onAddToCart: (product) => _addToCart(product),
        onProductTap: _openProductDetails,
        onShopDealsTap: () {
          if (_categories.isNotEmpty) {
            _selectCategory(_categories.first.name);
          }
        },
        onOpenCartTab: () => setState(() => _selectedTabIndex = 2),
        onOpenAccountTab: () => setState(() => _selectedTabIndex = 4),
        cartCount: _activeCartBadgeCount,
      ),
      _CategoriesTab(
        categories: _categories,
        isCatalogLoading: _isCatalogLoading,
        catalogLoadError: _catalogLoadError,
        onRetryLoadCatalog: _loadCatalog,
        selectedCategory: _selectedCategory,
        onCategoryPicked: (categoryName) {
          setState(() {
            _selectedCategory = categoryName;
            _selectedTabIndex = 0;
          });
        },
      ),
      _CartTab(
        isApprovedDealer: _isApprovedDealer,
        isPendingDealer: _isPendingDealer,
        cartQuantities: _activeCartMap,
        findProductBySku: _findProductBySku,
        onUpdateQuantity: _updateCartQuantity,
        onRemoveProduct: _removeFromCart,
        onClearCart: _clearCart,
        onProductTap: _openProductDetails,
        onBrowseProducts: () => setState(() => _selectedTabIndex = 0),
        onOpenAccountTab: () => setState(() => _selectedTabIndex = 4),
      ),
      _WishlistTab(
        wishlistIds: _wishlistIds,
        products: _products,
        isApprovedDealer: _isApprovedDealer,
        isPendingDealer: _isPendingDealer,
        onToggleWishlist: _toggleWishlist,
        onAddToCart: (product) => _addToCart(product),
        onProductTap: _openProductDetails,
      ),
      _AccountTab(
        currentAccount: _currentAccount,
        onLogin: _loginAccount,
        onRegister: _registerAccount,
        onLogout: _logoutAccount,
        onToggleDemoApproval: _toggleDemoDealerApproval,
      ),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _selectedTabIndex,
        children: pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedTabIndex,
        onDestinationSelected: (index) {
          setState(() => _selectedTabIndex = index);
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          const NavigationDestination(
            icon: Icon(Icons.grid_view_outlined),
            selectedIcon: Icon(Icons.grid_view_rounded),
            label: 'Categories',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _activeCartBadgeCount > 0,
              backgroundColor: AppColors.gold,
              textColor: AppColors.navyBlue,
              label: Text('$_activeCartBadgeCount'),
              child: const Icon(Icons.shopping_cart_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: _activeCartBadgeCount > 0,
              backgroundColor: AppColors.gold,
              textColor: AppColors.navyBlue,
              label: Text('$_activeCartBadgeCount'),
              child: const Icon(Icons.shopping_cart_rounded),
            ),
            label: 'Cart',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _visibleWishlistCount > 0,
              backgroundColor: AppColors.navyBlue,
              textColor: AppColors.white,
              label: Text('$_visibleWishlistCount'),
              child: const Icon(Icons.favorite_border_rounded),
            ),
            selectedIcon: Badge(
              isLabelVisible: _visibleWishlistCount > 0,
              backgroundColor: AppColors.navyBlue,
              textColor: AppColors.white,
              label: Text('$_visibleWishlistCount'),
              child: const Icon(Icons.favorite_rounded),
            ),
            label: 'Wishlist',
          ),
          const NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Account',
          ),
        ],
      ),
    );
  }
}

/// Customer / Dealer Home Screen for Bhuse Machinary.
class _HomeScreen extends StatelessWidget {
  const _HomeScreen({
    required this.products,
    required this.categories,
    required this.isCatalogLoading,
    required this.catalogLoadError,
    required this.onRetryLoadCatalog,
    required this.searchController,
    required this.searchQuery,
    required this.selectedCategory,
    required this.wishlistIds,
    required this.currentAccount,
    required this.isApprovedDealer,
    required this.isPendingDealer,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onSelectCategory,
    required this.onToggleWishlist,
    required this.onAddToCart,
    required this.onProductTap,
    required this.onShopDealsTap,
    required this.onOpenCartTab,
    required this.onOpenAccountTab,
    required this.cartCount,
  });

  final List<Product> products;
  final List<ProductCategory> categories;
  final bool isCatalogLoading;
  final String? catalogLoadError;
  final VoidCallback onRetryLoadCatalog;
  final TextEditingController searchController;
  final String searchQuery;
  final String? selectedCategory;
  final Set<String> wishlistIds;
  final DemoAccount? currentAccount;
  final bool isApprovedDealer;
  final bool isPendingDealer;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final ValueChanged<String?> onSelectCategory;
  final ValueChanged<Product> onToggleWishlist;
  final ValueChanged<Product> onAddToCart;
  final ValueChanged<Product> onProductTap;
  final VoidCallback onShopDealsTap;
  final VoidCallback onOpenCartTab;
  final VoidCallback onOpenAccountTab;
  final int cartCount;

  List<Product> get _filteredProducts {
    final query = searchQuery.trim().toLowerCase();
    return products.where((product) {
      final matchesCategory =
          selectedCategory == null || product.category == selectedCategory;
      final matchesQuery = query.isEmpty ||
          product.skuId.toLowerCase().contains(query) ||
          product.name.toLowerCase().contains(query) ||
          product.category.toLowerCase().contains(query) ||
          product.subcategory.toLowerCase().contains(query) ||
          product.notes.toLowerCase().contains(query);
      return matchesCategory && matchesQuery;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final filteredProducts = _filteredProducts;

    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final horizontalPadding = width >= 600 ? 24.0 : 16.0;
          final crossAxisCount = width >= 960
              ? 4
              : width >= 640
                  ? 3
                  : 2;

          return CustomScrollView(
            slivers: [
              // Top brand header, role indicator, and search bar
              SliverToBoxAdapter(
                child: Container(
                  color: AppColors.white,
                  padding: EdgeInsets.fromLTRB(
                    horizontalPadding,
                    12,
                    horizontalPadding,
                    16,
                  ),
                  child: Column(
                    children: [
                      _BrandHeader(
                        cartCount: cartCount,
                        currentAccount: currentAccount,
                        onCartTap: onOpenCartTab,
                        onAccountTap: onOpenAccountTab,
                      ),
                      const SizedBox(height: 14),
                      _SearchInput(
                        controller: searchController,
                        hasText: searchQuery.isNotEmpty,
                        onChanged: onSearchChanged,
                        onClear: onClearSearch,
                      ),
                    ],
                  ),
                ),
              ),

              // Pending dealer notice banner when dealer is awaiting verification
              if (isPendingDealer)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    horizontalPadding,
                    14,
                    horizontalPadding,
                    0,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: _PendingDealerBanner(
                      onViewAccountTap: onOpenAccountTab,
                    ),
                  ),
                )
              else if (isApprovedDealer)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    horizontalPadding,
                    14,
                    horizontalPadding,
                    0,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.goldSoft,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.gold),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.inventory_2_outlined,
                            color: AppColors.navyBlue,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Dealer Wholesale Pricing Pending Data: Genuine wholesale pack prices and pack sizes are not yet configured for catalogue SKUs.',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.navyBlue,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Promotional banner
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  16,
                  horizontalPadding,
                  8,
                ),
                sliver: SliverToBoxAdapter(
                  child: _PromoBanner(
                    isApprovedDealer: isApprovedDealer,
                    totalProducts: products.length,
                    onActionTap: onShopDealsTap,
                  ),
                ),
              ),

              // Horizontal categories header & strip
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  14,
                  horizontalPadding,
                  10,
                ),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Shop by Category',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navyBlue,
                        ),
                      ),
                      if (selectedCategory != null)
                        TextButton(
                          onPressed: () => onSelectCategory(null),
                          child: const Text(
                            'Show All',
                            style: TextStyle(
                              color: AppColors.navyBlue,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (categories.isNotEmpty)
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 104,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                      itemCount: categories.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, index) {
                        final category = categories[index];
                        final isSelected = selectedCategory == category.name;
                        return _CategoryChipCard(
                          category: category,
                          isSelected: isSelected,
                          onTap: () => onSelectCategory(category.name),
                        );
                      },
                    ),
                  ),
                ),

              // Featured Products section title
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  20,
                  horizontalPadding,
                  12,
                ),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          selectedCategory ??
                              (isApprovedDealer || isPendingDealer
                                  ? 'Wholesale Dealer Catalogue'
                                  : 'Product Catalogue'),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navyBlue,
                          ),
                        ),
                      ),
                      Text(
                        '${filteredProducts.length} items',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppColors.mutedText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Loading, error, empty state, or responsive product grid
              if (isCatalogLoading)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(color: AppColors.navyBlue),
                          SizedBox(height: 12),
                          Text(
                            'Loading BM Group catalogue...',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: AppColors.navyBlue,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else if (catalogLoadError != null)
                SliverPadding(
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding,
                    vertical: 20,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: AppColors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppColors.borderGrey),
                      ),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            size: 44,
                            color: AppColors.errorRed,
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Failed to load product catalogue',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navyBlue,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            catalogLoadError!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.mutedText,
                            ),
                          ),
                          const SizedBox(height: 14),
                          FilledButton(
                            onPressed: onRetryLoadCatalog,
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.navyBlue,
                            ),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else if (filteredProducts.isEmpty)
                SliverPadding(
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPadding,
                    vertical: 28,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: AppColors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppColors.borderGrey),
                      ),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.search_off_rounded,
                            size: 44,
                            color: AppColors.mutedText,
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'No matching spare parts or tools found',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: AppColors.navyBlue,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Try another keyword, SKU ID, or clear your selected category.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.mutedText,
                            ),
                          ),
                          const SizedBox(height: 14),
                          OutlinedButton(
                            onPressed: () {
                              onClearSearch();
                              onSelectCategory(null);
                            },
                            child: const Text('Reset Filters'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    horizontalPadding,
                    0,
                    horizontalPadding,
                    24,
                  ),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      mainAxisExtent: isApprovedDealer || isPendingDealer
                          ? 290
                          : 278,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final product = filteredProducts[index];
                        return _ProductCard(
                          product: product,
                          isApprovedDealer: isApprovedDealer,
                          isPendingDealer: isPendingDealer,
                          isWishlisted: wishlistIds.contains(product.skuId),
                          onTap: () => onProductTap(product),
                          onWishlistTap: () => onToggleWishlist(product),
                          onAddToCart: () => onAddToCart(product),
                        );
                      },
                      childCount: filteredProducts.length,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Product Details screen adapting pricing & quantity rules for Customer vs Dealer.
class ProductDetailsScreen extends StatefulWidget {
  const ProductDetailsScreen({
    super.key,
    required this.product,
    required this.isApprovedDealer,
    required this.isPendingDealer,
    required this.initiallyWishlisted,
    required this.onToggleWishlist,
    required this.onAddToCart,
  });

  final Product product;
  final bool isApprovedDealer;
  final bool isPendingDealer;
  final bool initiallyWishlisted;
  final VoidCallback onToggleWishlist;
  final ValueChanged<int> onAddToCart;

  @override
  State<ProductDetailsScreen> createState() => _ProductDetailsScreenState();
}

class _ProductDetailsScreenState extends State<ProductDetailsScreen> {
  late int _quantity;
  late bool _isWishlisted;

  int get _minimumQuantity => widget.isApprovedDealer
      ? (widget.product.dealerMinPacks ?? 1)
      : 1;

  bool get _canPurchase {
    if (widget.isPendingDealer) return false;
    if (widget.isApprovedDealer) {
      return widget.product.hasValidDealerPricing;
    }
    return widget.product.hasValidCustomerPrice;
  }

  @override
  void initState() {
    super.initState();
    _quantity = _minimumQuantity;
    _isWishlisted = widget.initiallyWishlisted;
  }

  void _incrementQuantity() {
    if (_quantity >= 99) return;
    setState(() => _quantity++);
  }

  void _decrementQuantity() {
    if (_quantity <= _minimumQuantity) return;
    setState(() => _quantity--);
  }

  void _handleWishlistTap() {
    setState(() => _isWishlisted = !_isWishlisted);
    widget.onToggleWishlist();
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final categoryIcon = ProductCatalogLoader.iconForCategory(product.category);
    final double? unitPrice = widget.isApprovedDealer
        ? product.dealerPackPrice
        : product.price;
    final double? totalForSelection =
        unitPrice != null && unitPrice > 0 ? unitPrice * _quantity : null;
    final int? dealerTotalPieces = product.dealerPackSize != null
        ? _quantity * product.dealerPackSize!
        : null;
    final String unitDisplay =
        product.unit.isNotEmpty ? product.unit : 'Not specified';
    final String moqDisplay = product.moq != null
        ? (product.unit.isNotEmpty
            ? '${product.moq} ${product.unit}'
            : '${product.moq}')
        : 'Not specified';

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.isApprovedDealer || widget.isPendingDealer
              ? 'Wholesale Product Details'
              : 'Product Details',
        ),
        actions: [
          IconButton(
            onPressed: _handleWishlistTap,
            tooltip: _isWishlisted ? 'Remove from Wishlist' : 'Save to Wishlist',
            icon: Icon(
              _isWishlisted
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              color: _isWishlisted ? Colors.redAccent : AppColors.navyBlue,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Product image showcase
                  Stack(
                    children: [
                      _ProductImageBox(
                        icon: categoryIcon,
                        imagePath: product.imagePath,
                        height: 230,
                        iconSize: 88,
                        borderRadius: 22,
                        backgroundColor: AppColors.white,
                        showBorder: true,
                      ),
                      Positioned(
                        top: 14,
                        left: 14,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: widget.isApprovedDealer
                                ? AppColors.navyBlue
                                : AppColors.gold,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            widget.isApprovedDealer &&
                                    product.hasValidDealerPricing
                                ? 'BULK PACK • ${product.dealerPackSummary}'
                                : 'SKU: ${product.skuId}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: widget.isApprovedDealer
                                  ? AppColors.gold
                                  : AppColors.navyBlue,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Category & Subcategory pills
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.goldSoft,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          product.category.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.7,
                            color: AppColors.navyBlue,
                          ),
                        ),
                      ),
                      if (product.subcategory.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.borderGrey),
                          ),
                          child: Text(
                            product.subcategory,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.navyBlue,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Product name & role-specific price
                  Text(
                    product.name,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navyBlue,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (widget.isPendingDealer)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.warningBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppColors.gold.withValues(alpha: 0.7),
                        ),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.hourglass_top_rounded,
                            color: AppColors.warningAmber,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Wholesale pricing & pack ordering are locked until admin verifies your dealer account.',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.warningAmber,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (widget.isApprovedDealer)
                    if (product.hasValidDealerPricing)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                _formatPrice(product.dealerPackPrice!),
                                style: const TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.navyBlue,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '/ ${product.dealerPackUnit} (${product.dealerPackSize} pcs)',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.mutedText,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Min order: ${product.dealerMinPacks ?? 1} ${product.dealerPackUnit}(s)',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.successGreen,
                            ),
                          ),
                        ],
                      )
                    else
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.goldSoft,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppColors.gold.withValues(alpha: 0.7),
                          ),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              color: AppColors.navyBlue,
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Dealer pricing & pack size unavailable for this SKU. Wholesale ordering is disabled until genuine dealer pricing is supplied.',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.navyBlue,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                  else if (product.hasValidCustomerPrice)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              _formatPrice(product.price!),
                              style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                color: AppColors.navyBlue,
                              ),
                            ),
                            if (product.unit.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Text(
                                '/ ${product.unit}',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.mutedText,
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (product.hasValidMrp) ...[
                          const SizedBox(height: 4),
                          Text(
                            'MRP: ${_formatPrice(product.mrp!)}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.mutedText,
                              decoration: product.mrp! > product.price!
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                        ],
                      ],
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.errorBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFECACA)),
                      ),
                      child: const Text(
                        'Price unavailable',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.errorRed,
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),

                  // Catalogue specifications card (from CSV fields only)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.borderGrey),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Catalogue Details',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navyBlue,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _CatalogueMetaRow(label: 'SKU ID', value: product.skuId),
                        _CatalogueMetaRow(label: 'Unit', value: unitDisplay),
                        _CatalogueMetaRow(label: 'MOQ', value: moqDisplay),
                        if (product.gstNote.isNotEmpty)
                          _CatalogueMetaRow(
                            label: 'GST Note',
                            value: product.gstNote,
                          ),
                        if (product.sourceCatalog.isNotEmpty)
                          _CatalogueMetaRow(
                            label: 'Catalog',
                            value: product.sourceCatalog,
                          ),
                        if (product.notes.isNotEmpty) ...[
                          const Divider(height: 18, color: AppColors.borderGrey),
                          const Text(
                            'Notes',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navyBlue,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            product.notes,
                            style: const TextStyle(
                              fontSize: 13.5,
                              height: 1.5,
                              color: AppColors.mutedText,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Wholesale pack rule box when genuine dealer data exists
                  if (widget.isApprovedDealer && product.hasValidDealerPricing) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.goldSoft,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: AppColors.gold.withValues(alpha: 0.7),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                Icons.inventory_2_rounded,
                                size: 18,
                                color: AppColors.navyBlue,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Dealer Bulk Pack Rules',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.navyBlue,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '• Sold in predefined ${product.dealerPackUnit}s only (${product.dealerPackSize} pcs per ${product.dealerPackUnit}).\n'
                            '• Minimum order quantity: ${product.dealerMinPacks ?? 1} ${product.dealerPackUnit}(s).',
                            style: const TextStyle(
                              fontSize: 12.5,
                              height: 1.45,
                              color: AppColors.navyBlue,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Quantity selector card (shown only when purchasing is enabled)
                  if (_canPurchase) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppColors.borderGrey),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.isApprovedDealer
                                      ? 'Pack Quantity (${product.dealerPackUnit}s)'
                                      : (product.unit.isNotEmpty
                                          ? 'Quantity (${product.unit})'
                                          : 'Quantity'),
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navyBlue,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  widget.isApprovedDealer &&
                                          dealerTotalPieces != null
                                      ? '$_quantity ${product.dealerPackUnit}(s) = $dealerTotalPieces pieces'
                                      : 'Select units to add',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.mutedText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          _QuantityStepper(
                            quantity: _quantity,
                            minQuantity: _minimumQuantity,
                            onDecrement: _decrementQuantity,
                            onIncrement: _incrementQuantity,
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: AppColors.white,
          border: Border(top: BorderSide(color: AppColors.borderGrey)),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: !_canPurchase
                ? Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.isPendingDealer
                              ? 'Wholesale ordering disabled until admin approves your dealer account.'
                              : (widget.isApprovedDealer
                                  ? 'Dealer pricing unavailable for this product.'
                                  : 'Price unavailable — this product cannot be added to cart.'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: widget.isPendingDealer
                                ? AppColors.warningAmber
                                : AppColors.errorRed,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.navyBlue,
                          foregroundColor: AppColors.white,
                        ),
                        child: const Text('Back'),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.isApprovedDealer && dealerTotalPieces != null
                                ? '$_quantity ${product.dealerPackUnit}(s) • $dealerTotalPieces pcs'
                                : (_quantity > 1
                                    ? 'Total ($_quantity items)'
                                    : 'Price'),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.mutedText,
                            ),
                          ),
                          Text(
                            totalForSelection != null
                                ? _formatPrice(totalForSelection)
                                : 'Price unavailable',
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: AppColors.navyBlue,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => widget.onAddToCart(_quantity),
                          style: FilledButton.styleFrom(
                            backgroundColor: widget.isApprovedDealer
                                ? AppColors.gold
                                : AppColors.navyBlue,
                            foregroundColor: widget.isApprovedDealer
                                ? AppColors.navyBlue
                                : AppColors.white,
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: Icon(
                            Icons.shopping_cart_outlined,
                            color: widget.isApprovedDealer
                                ? AppColors.navyBlue
                                : AppColors.gold,
                          ),
                          label: Text(
                            widget.isApprovedDealer
                                ? 'Add Pack to Cart'
                                : 'Add to Cart',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _CatalogueMetaRow extends StatelessWidget {
  const _CatalogueMetaRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.mutedText,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppColors.navyBlue,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Top header displaying the Bhuse Machinary logo, active mode pill, and cart shortcut.
class _BrandHeader extends StatelessWidget {
  const _BrandHeader({
    required this.cartCount,
    required this.currentAccount,
    required this.onCartTap,
    required this.onAccountTap,
  });

  final int cartCount;
  final DemoAccount? currentAccount;
  final VoidCallback onCartTap;
  final VoidCallback onAccountTap;

  @override
  Widget build(BuildContext context) {
    final String subtitleText;
    final Color subtitleColor;
    if (currentAccount == null) {
      subtitleText = 'Retail Store • Guest Browsing';
      subtitleColor = AppColors.mutedText;
    } else if (currentAccount!.isApprovedDealer) {
      subtitleText = 'Dealer Wholesale • Approved';
      subtitleColor = AppColors.successGreen;
    } else if (currentAccount!.isDealer) {
      subtitleText = 'Dealer • Pending Verification';
      subtitleColor = AppColors.warningAmber;
    } else {
      subtitleText = 'Customer • ${currentAccount!.fullName}';
      subtitleColor = AppColors.navyBlue;
    }

    return Row(
      children: [
        Container(
          width: 46,
          height: 46,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: AppColors.lightGrey,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.borderGrey),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.asset(
              'assets/images/bm_group_logo.png',
              fit: BoxFit.contain,
              // Fallback shown if the asset file is missing at runtime.
              errorBuilder: (context, error, stackTrace) {
                return Container(
                  color: AppColors.navyBlue,
                  alignment: Alignment.center,
                  child: const Text(
                    'BM',
                    style: TextStyle(
                      color: AppColors.gold,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: InkWell(
            onTap: onAccountTap,
            borderRadius: BorderRadius.circular(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Bhuse Machinary',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navyBlue,
                    letterSpacing: -0.2,
                  ),
                ),
                Text(
                  subtitleText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: subtitleColor,
                  ),
                ),
              ],
            ),
          ),
        ),
        IconButton.filledTonal(
          onPressed: onCartTap,
          style: IconButton.styleFrom(
            backgroundColor: AppColors.lightGrey,
            foregroundColor: AppColors.navyBlue,
          ),
          tooltip: 'View Cart',
          icon: Badge(
            isLabelVisible: cartCount > 0,
            backgroundColor: AppColors.gold,
            textColor: AppColors.navyBlue,
            label: Text('$cartCount'),
            child: const Icon(Icons.shopping_bag_outlined),
          ),
        ),
      ],
    );
  }
}

/// Warning banner displayed when a Dealer account is waiting for admin verification.
class _PendingDealerBanner extends StatelessWidget {
  const _PendingDealerBanner({required this.onViewAccountTap});

  final VoidCallback onViewAccountTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.warningBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.gold),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.verified_user_outlined,
            color: AppColors.warningAmber,
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Dealer Verification Pending',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navyBlue,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Wholesale prices and pack ordering are disabled until admin approves your account.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.warningAmber,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: onViewAccountTap,
            child: const Text(
              'Status',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: AppColors.navyBlue,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Search bar with required placeholder text.
class _SearchInput extends StatelessWidget {
  const _SearchInput({
    required this.controller,
    required this.hasText,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final bool hasText;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search tools, machinery and hardware',
        hintStyle: const TextStyle(
          color: AppColors.mutedText,
          fontSize: 14,
        ),
        prefixIcon: const Icon(
          Icons.search_rounded,
          color: AppColors.navyBlue,
        ),
        suffixIcon: hasText
            ? IconButton(
                onPressed: onClear,
                icon: const Icon(Icons.close_rounded, size: 20),
                color: AppColors.mutedText,
              )
            : const Icon(
                Icons.tune_rounded,
                color: AppColors.gold,
                size: 20,
              ),
        filled: true,
        fillColor: AppColors.lightGrey,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.borderGrey),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.borderGrey),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.navyBlue, width: 1.5),
        ),
      ),
    );
  }
}

/// Premium navy-and-gold promotional hero banner.
class _PromoBanner extends StatelessWidget {
  const _PromoBanner({
    required this.isApprovedDealer,
    required this.totalProducts,
    required this.onActionTap,
  });

  final bool isApprovedDealer;
  final int totalProducts;
  final VoidCallback onActionTap;

  @override
  Widget build(BuildContext context) {
    final countLabel = totalProducts > 0 ? '$totalProducts ' : '';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.navyBlue, AppColors.navyDark],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppColors.navyBlue.withValues(alpha: 0.18),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.gold.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: AppColors.gold.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Text(
                    isApprovedDealer
                        ? 'DEALER WHOLESALE PORTAL'
                        : 'BM GROUP CATALOGUE',
                    style: const TextStyle(
                      color: AppColors.gold,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  isApprovedDealer
                      ? 'Bulk Packs & Trade Pricing'
                      : 'Genuine Spare Parts & Tools',
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  isApprovedDealer
                      ? 'Wholesale pricing and pack rules will apply once genuine trade data is configured.'
                      : 'Browse ${countLabel}brush cutter, chainsaw, earth auger & dairy parts.',
                  style: const TextStyle(
                    color: Color(0xFFD0D9E6),
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: onActionTap,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.gold,
                    foregroundColor: AppColors.navyBlue,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Explore Spare Parts',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 78,
            height: 78,
            decoration: BoxDecoration(
              color: AppColors.white.withValues(alpha: 0.08),
              shape: BoxShape.circle,
              border: Border.all(
                color: AppColors.gold.withValues(alpha: 0.4),
              ),
            ),
            child: Icon(
              isApprovedDealer
                  ? Icons.inventory_2_rounded
                  : Icons.precision_manufacturing_rounded,
              size: 40,
              color: AppColors.gold,
            ),
          ),
        ],
      ),
    );
  }
}

/// Horizontal category tile widget.
class _CategoryChipCard extends StatelessWidget {
  const _CategoryChipCard({
    required this.category,
    required this.isSelected,
    required this.onTap,
  });

  final ProductCategory category;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isSelected ? AppColors.navyBlue : AppColors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: 128,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected ? AppColors.navyBlue : AppColors.borderGrey,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: isSelected ? AppColors.gold : AppColors.lightGrey,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  category.icon,
                  size: 21,
                  color: AppColors.navyBlue,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                category.name,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                  color: isSelected ? AppColors.white : AppColors.navyBlue,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Product card adapting retail vs. wholesale dealer pricing and real CSV assets.
class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.product,
    required this.isApprovedDealer,
    required this.isPendingDealer,
    required this.isWishlisted,
    required this.onTap,
    required this.onWishlistTap,
    required this.onAddToCart,
  });

  final Product product;
  final bool isApprovedDealer;
  final bool isPendingDealer;
  final bool isWishlisted;
  final VoidCallback onTap;
  final VoidCallback onWishlistTap;
  final VoidCallback onAddToCart;

  @override
  Widget build(BuildContext context) {
    final categoryIcon = ProductCatalogLoader.iconForCategory(product.category);
    final bool canPurchase = !isPendingDealer &&
        (isApprovedDealer
            ? product.hasValidDealerPricing
            : product.hasValidCustomerPrice);
    final String topBadge = isApprovedDealer && product.hasValidDealerPricing
        ? product.dealerPackSummary
        : product.skuId;

    return Material(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.borderGrey),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  _ProductImageBox(
                    icon: categoryIcon,
                    imagePath: product.imagePath,
                    height: 112,
                    iconSize: 46,
                    borderRadius: 12,
                  ),
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isApprovedDealer
                            ? AppColors.navyBlue
                            : AppColors.gold,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        topBadge,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: isApprovedDealer
                              ? AppColors.gold
                              : AppColors.navyBlue,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: InkWell(
                      onTap: onWishlistTap,
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          color: AppColors.white,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          isWishlisted
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 16,
                          color: isWishlisted
                              ? Colors.redAccent
                              : AppColors.mutedText,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                product.subcategory.isNotEmpty
                    ? product.subcategory
                    : product.category,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.mutedText,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                product.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navyBlue,
                ),
              ),
              const Spacer(),
              if (product.unit.isNotEmpty || product.moq != null)
                Text(
                  [
                    if (product.unit.isNotEmpty) 'Unit: ${product.unit}',
                    if (product.moq != null) 'MOQ: ${product.moq}',
                  ].join(' • '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.mutedText,
                  ),
                ),
              const SizedBox(height: 6),
              if (isPendingDealer)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.warningBg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'Pending Approval',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.warningAmber,
                    ),
                  ),
                )
              else
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: isApprovedDealer
                          ? (product.hasValidDealerPricing
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _formatPrice(product.dealerPackPrice!),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.navyBlue,
                                      ),
                                    ),
                                    Text(
                                      'per ${product.dealerPackUnit}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: AppColors.mutedText,
                                      ),
                                    ),
                                  ],
                                )
                              : const Text(
                                  'Dealer pricing unavailable',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.mutedText,
                                  ),
                                ))
                          : (product.hasValidCustomerPrice
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _formatPrice(product.price!),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.navyBlue,
                                      ),
                                    ),
                                    if (product.hasValidMrp &&
                                        product.mrp! > product.price!)
                                      Text(
                                        'MRP ${_formatPrice(product.mrp!)}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          color: AppColors.mutedText,
                                          decoration:
                                              TextDecoration.lineThrough,
                                        ),
                                      ),
                                  ],
                                )
                              : const Text(
                                  'Price unavailable',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.errorRed,
                                  ),
                                )),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: canPurchase ? onAddToCart : null,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: !canPurchase
                              ? AppColors.lightGrey
                              : (isApprovedDealer
                                  ? AppColors.gold
                                  : AppColors.navyBlue),
                          borderRadius: BorderRadius.circular(10),
                          border: !canPurchase
                              ? Border.all(color: AppColors.borderGrey)
                              : null,
                        ),
                        child: Icon(
                          canPurchase
                              ? Icons.add_shopping_cart_rounded
                              : Icons.block_rounded,
                          size: 17,
                          color: !canPurchase
                              ? AppColors.mutedText
                              : (isApprovedDealer
                                  ? AppColors.navyBlue
                                  : AppColors.gold),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reusable product image box rendering asset images with fallback icon.
class _ProductImageBox extends StatelessWidget {
  const _ProductImageBox({
    required this.icon,
    required this.height,
    required this.iconSize,
    required this.borderRadius,
    this.imagePath,
    this.width = double.infinity,
    this.backgroundColor = AppColors.lightGrey,
    this.showBorder = false,
  });

  final IconData icon;
  final String? imagePath;
  final double height;
  final double width;
  final double iconSize;
  final double borderRadius;
  final Color backgroundColor;
  final bool showBorder;

  @override
  Widget build(BuildContext context) {
    final Widget fallbackIcon = Center(
      child: Icon(
        icon,
        size: iconSize,
        color: AppColors.navyBlue,
      ),
    );

    return Container(
      height: height,
      width: width,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(borderRadius),
        border: showBorder ? Border.all(color: AppColors.borderGrey) : null,
      ),
      child: imagePath != null && imagePath!.isNotEmpty
          ? ClipRRect(
              borderRadius: BorderRadius.circular(borderRadius),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Image.asset(
                  imagePath!,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stackTrace) => fallbackIcon,
                ),
              ),
            )
          : fallbackIcon,
    );
  }
}

/// Reusable minus/plus quantity selector respecting minimum quantity rules.
class _QuantityStepper extends StatelessWidget {
  const _QuantityStepper({
    required this.quantity,
    required this.onDecrement,
    required this.onIncrement,
    this.minQuantity = 1,
    this.compact = false,
  });

  final int quantity;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final int minQuantity;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final canDecrement = quantity > minQuantity;
    final buttonSize = compact ? 30.0 : 36.0;
    final iconSize = compact ? 16.0 : 18.0;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.lightGrey,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderGrey),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: buttonSize,
            height: buttonSize,
            child: IconButton(
              onPressed: canDecrement ? onDecrement : null,
              padding: EdgeInsets.zero,
              iconSize: iconSize,
              color: AppColors.navyBlue,
              disabledColor: AppColors.mutedText.withValues(alpha: 0.45),
              tooltip: canDecrement
                  ? 'Decrease quantity'
                  : 'Minimum quantity reached',
              icon: const Icon(Icons.remove_rounded),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 12),
            child: Text(
              '$quantity',
              style: TextStyle(
                fontSize: compact ? 13.5 : 15,
                fontWeight: FontWeight.w800,
                color: AppColors.navyBlue,
              ),
            ),
          ),
          SizedBox(
            width: buttonSize,
            height: buttonSize,
            child: IconButton(
              onPressed: onIncrement,
              padding: EdgeInsets.zero,
              iconSize: iconSize,
              color: AppColors.navyBlue,
              tooltip: 'Increase quantity',
              icon: const Icon(Icons.add_rounded),
            ),
          ),
        ],
      ),
    );
  }
}

/// Categories tab showing dynamic departments generated from the CSV catalogue.
class _CategoriesTab extends StatelessWidget {
  const _CategoriesTab({
    required this.categories,
    required this.isCatalogLoading,
    required this.catalogLoadError,
    required this.onRetryLoadCatalog,
    required this.selectedCategory,
    required this.onCategoryPicked,
  });

  final List<ProductCategory> categories;
  final bool isCatalogLoading;
  final String? catalogLoadError;
  final VoidCallback onRetryLoadCatalog;
  final String? selectedCategory;
  final ValueChanged<String> onCategoryPicked;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Categories')),
      body: isCatalogLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.navyBlue),
            )
          : catalogLoadError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          catalogLoadError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppColors.mutedText),
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: onRetryLoadCatalog,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.navyBlue,
                          ),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: categories.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final category = categories[index];
                    final isSelected = selectedCategory == category.name;
                    return ListTile(
                      onTap: () => onCategoryPicked(category.name),
                      tileColor: AppColors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: isSelected
                              ? AppColors.navyBlue
                              : AppColors.borderGrey,
                        ),
                      ),
                      leading: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color:
                              isSelected ? AppColors.gold : AppColors.lightGrey,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(category.icon, color: AppColors.navyBlue),
                      ),
                      title: Text(
                        category.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.navyBlue,
                        ),
                      ),
                      subtitle: Text('${category.itemCount} products available'),
                      trailing: const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.navyBlue,
                      ),
                    );
                  },
                ),
    );
  }
}

/// Cart tab following separate Customer (pieces) vs. Dealer (packs + MOQ) rules.
class _CartTab extends StatelessWidget {
  const _CartTab({
    required this.isApprovedDealer,
    required this.isPendingDealer,
    required this.cartQuantities,
    required this.findProductBySku,
    required this.onUpdateQuantity,
    required this.onRemoveProduct,
    required this.onClearCart,
    required this.onProductTap,
    required this.onBrowseProducts,
    required this.onOpenAccountTab,
  });

  final bool isApprovedDealer;
  final bool isPendingDealer;
  final Map<String, int> cartQuantities;
  final Product? Function(String skuId) findProductBySku;
  final void Function(Product product, int delta) onUpdateQuantity;
  final ValueChanged<Product> onRemoveProduct;
  final VoidCallback onClearCart;
  final ValueChanged<Product> onProductTap;
  final VoidCallback onBrowseProducts;
  final VoidCallback onOpenAccountTab;

  @override
  Widget build(BuildContext context) {
    if (isPendingDealer) {
      return Scaffold(
        appBar: AppBar(title: const Text('Wholesale Cart')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    color: AppColors.warningBg,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.gold),
                  ),
                  child: const Icon(
                    Icons.verified_user_outlined,
                    size: 40,
                    color: AppColors.warningAmber,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Wholesale Access Pending',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navyBlue,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Your dealer registration is awaiting admin verification. Once approved, you can order wholesale packs here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.mutedText,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: onOpenAccountTab,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.navyBlue,
                    foregroundColor: AppColors.white,
                  ),
                  child: const Text('Check Approval Status'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final cartItems = <(Product, int)>[];
    double subtotal = 0;
    int totalCount = 0;
    bool hasInvalidPricing = false;

    for (final entry in cartQuantities.entries) {
      final product = findProductBySku(entry.key);
      if (product == null) continue;
      final bool itemValid = isApprovedDealer
          ? product.hasValidDealerPricing
          : product.hasValidCustomerPrice;
      final double unitPrice = isApprovedDealer
          ? (product.dealerPackPrice ?? 0)
          : (product.price ?? 0);
      if (!itemValid) {
        hasInvalidPricing = true;
      } else {
        subtotal += unitPrice * entry.value;
      }
      cartItems.add((product, entry.value));
      totalCount += entry.value;
    }

    final double deliveryFee = cartItems.isEmpty
        ? 0
        : (isApprovedDealer
            ? (subtotal >= 25000 ? 0 : 499)
            : (subtotal >= 2000 ? 0 : 149));
    final double total = subtotal + deliveryFee;
    final bool canSubmitOrder = cartItems.isNotEmpty && !hasInvalidPricing;

    final String baseTitle = isApprovedDealer ? 'Wholesale Cart' : 'My Cart';

    return Scaffold(
      appBar: AppBar(
        title: Text(
          cartItems.isEmpty ? baseTitle : '$baseTitle ($totalCount)',
        ),
        actions: [
          if (cartItems.isNotEmpty)
            TextButton(
              onPressed: onClearCart,
              child: const Text(
                'Clear',
                style: TextStyle(
                  color: AppColors.navyBlue,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
      body: cartItems.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        color: AppColors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.borderGrey),
                      ),
                      child: const Icon(
                        Icons.shopping_cart_outlined,
                        size: 40,
                        color: AppColors.navyBlue,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isApprovedDealer
                          ? 'Your wholesale cart is empty'
                          : 'Your cart is empty',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navyBlue,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isApprovedDealer
                          ? 'Wholesale dealer pricing and pack sizes are required before placing dealer bulk orders.'
                          : 'Add tools, safety gear, or spare parts from the catalog to see them here.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.mutedText,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: onBrowseProducts,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.navyBlue,
                        foregroundColor: AppColors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 13,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Browse Catalog',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                if (isApprovedDealer)
                  Container(
                    width: double.infinity,
                    color: AppColors.goldSoft,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: const Text(
                      'DEALER BULK CART • Quantities are in packs/boxes with MOQ enforced.',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navyBlue,
                      ),
                    ),
                  ),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: cartItems.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final (product, quantity) = cartItems[index];
                      final categoryIcon =
                          ProductCatalogLoader.iconForCategory(product.category);
                      final bool itemHasValidPrice = isApprovedDealer
                          ? product.hasValidDealerPricing
                          : product.hasValidCustomerPrice;
                      final double? unitPrice = isApprovedDealer
                          ? product.dealerPackPrice
                          : product.price;
                      final double? lineTotal =
                          itemHasValidPrice && unitPrice != null
                              ? unitPrice * quantity
                              : null;
                      final int minQuantity = isApprovedDealer
                          ? (product.dealerMinPacks ?? 1)
                          : 0;

                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: AppColors.borderGrey),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            InkWell(
                              onTap: () => onProductTap(product),
                              borderRadius: BorderRadius.circular(12),
                              child: _ProductImageBox(
                                icon: categoryIcon,
                                imagePath: product.imagePath,
                                width: 68,
                                height: 68,
                                iconSize: 32,
                                borderRadius: 12,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: InkWell(
                                          onTap: () => onProductTap(product),
                                          child: Text(
                                            product.name,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.navyBlue,
                                            ),
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        onPressed: () =>
                                            onRemoveProduct(product),
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(
                                          minWidth: 32,
                                          minHeight: 32,
                                        ),
                                        tooltip: 'Remove product',
                                        icon: const Icon(
                                          Icons.delete_outline_rounded,
                                          size: 20,
                                          color: AppColors.mutedText,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    !itemHasValidPrice
                                        ? (isApprovedDealer
                                            ? 'Dealer pricing unavailable'
                                            : 'Price unavailable')
                                        : (isApprovedDealer
                                            ? '${_formatPrice(unitPrice!)} / ${product.dealerPackUnit} (${quantity * product.dealerPackSize!} pcs)'
                                            : (product.unit.isNotEmpty
                                                ? '${_formatPrice(unitPrice!)} / ${product.unit}'
                                                : '${_formatPrice(unitPrice!)} each')),
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: itemHasValidPrice
                                          ? AppColors.mutedText
                                          : AppColors.errorRed,
                                    ),
                                  ),
                                  if (isApprovedDealer &&
                                      product.hasValidDealerPricing)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Text(
                                        'Pack: ${product.dealerPackSummary} • Min: ${product.dealerMinPacks ?? 1} ${product.dealerPackUnit}(s)',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.gold,
                                        ),
                                      ),
                                    ),
                                  const SizedBox(height: 10),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      _QuantityStepper(
                                        quantity: quantity,
                                        minQuantity: minQuantity,
                                        compact: true,
                                        onDecrement: () =>
                                            onUpdateQuantity(product, -1),
                                        onIncrement: () =>
                                            onUpdateQuantity(product, 1),
                                      ),
                                      Text(
                                        lineTotal != null
                                            ? _formatPrice(lineTotal)
                                            : 'Unavailable',
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.navyBlue,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),

                // Subtotal & Total summary bar
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: const BoxDecoration(
                    color: AppColors.white,
                    border: Border(top: BorderSide(color: AppColors.borderGrey)),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Subtotal',
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.mutedText,
                              ),
                            ),
                            Text(
                              _formatPrice(subtotal),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.navyBlue,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              isApprovedDealer ? 'Bulk Freight' : 'Delivery',
                              style: const TextStyle(
                                fontSize: 14,
                                color: AppColors.mutedText,
                              ),
                            ),
                            Text(
                              deliveryFee == 0
                                  ? 'Free'
                                  : _formatPrice(deliveryFee),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: deliveryFee == 0
                                    ? AppColors.successGreen
                                    : AppColors.navyBlue,
                              ),
                            ),
                          ],
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 10),
                          child: Divider(
                            height: 1,
                            color: AppColors.borderGrey,
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Total',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.mutedText,
                                  ),
                                ),
                                Text(
                                  _formatPrice(total),
                                  style: const TextStyle(
                                    fontSize: 21,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.navyBlue,
                                  ),
                                ),
                              ],
                            ),
                            FilledButton(
                              onPressed: canSubmitOrder
                                  ? () {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            isApprovedDealer
                                                ? 'Demo mode: wholesale PO & payment will be connected later.'
                                                : 'Demo mode: checkout and payment will be connected later.',
                                          ),
                                          backgroundColor: AppColors.navyBlue,
                                          behavior: SnackBarBehavior.floating,
                                        ),
                                      );
                                    }
                                  : null,
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.gold,
                                foregroundColor: AppColors.navyBlue,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 22,
                                  vertical: 14,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: Text(
                                isApprovedDealer
                                    ? 'Submit Wholesale Order'
                                    : 'Request Quote',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// Wishlist tab displaying saved items using active Customer/Dealer pricing.
class _WishlistTab extends StatelessWidget {
  const _WishlistTab({
    required this.wishlistIds,
    required this.products,
    required this.isApprovedDealer,
    required this.isPendingDealer,
    required this.onToggleWishlist,
    required this.onAddToCart,
    required this.onProductTap,
  });

  final Set<String> wishlistIds;
  final List<Product> products;
  final bool isApprovedDealer;
  final bool isPendingDealer;
  final ValueChanged<Product> onToggleWishlist;
  final ValueChanged<Product> onAddToCart;
  final ValueChanged<Product> onProductTap;

  @override
  Widget build(BuildContext context) {
    final savedProducts = products
        .where((product) => wishlistIds.contains(product.skuId))
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Wishlist')),
      body: savedProducts.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No saved items yet. Tap the heart icon on any product.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.mutedText),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: savedProducts.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final product = savedProducts[index];
                final categoryIcon =
                    ProductCatalogLoader.iconForCategory(product.category);
                final bool canPurchase = !isPendingDealer &&
                    (isApprovedDealer
                        ? product.hasValidDealerPricing
                        : product.hasValidCustomerPrice);
                final String priceText = isPendingDealer
                    ? 'Wholesale Price: Pending Approval'
                    : (isApprovedDealer
                        ? (product.hasValidDealerPricing
                            ? '${_formatPrice(product.dealerPackPrice!)} / ${product.dealerPackUnit}'
                            : 'Dealer pricing unavailable')
                        : (product.hasValidCustomerPrice
                            ? (product.unit.isNotEmpty
                                ? '${_formatPrice(product.price!)} / ${product.unit}'
                                : _formatPrice(product.price!))
                            : 'Price unavailable'));

                return ListTile(
                  onTap: () => onProductTap(product),
                  tileColor: AppColors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: AppColors.borderGrey),
                  ),
                  leading: _ProductImageBox(
                    icon: categoryIcon,
                    imagePath: product.imagePath,
                    width: 46,
                    height: 46,
                    iconSize: 24,
                    borderRadius: 12,
                  ),
                  title: Text(
                    product.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.navyBlue,
                    ),
                  ),
                  subtitle: Text(
                    priceText,
                    style: TextStyle(
                      color: isPendingDealer
                          ? AppColors.warningAmber
                          : (!canPurchase
                              ? AppColors.errorRed
                              : AppColors.mutedText),
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (canPurchase)
                        IconButton(
                          onPressed: () => onAddToCart(product),
                          tooltip: isApprovedDealer
                              ? 'Add Pack to Cart'
                              : 'Add to Cart',
                          icon: const Icon(Icons.add_shopping_cart_rounded),
                          color: AppColors.navyBlue,
                        ),
                      IconButton(
                        onPressed: () => onToggleWishlist(product),
                        tooltip: 'Remove from Wishlist',
                        icon: const Icon(Icons.favorite_rounded),
                        color: Colors.redAccent,
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

/// Callback signature for local Customer/Dealer login.
typedef AccountLoginCallback = String? Function({
  required AccountRole selectedRole,
  required String identifier,
  required String password,
});

/// Callback signature for local Customer/Dealer registration.
typedef AccountRegisterCallback = String? Function({
  required AccountRole role,
  required String fullName,
  required String phoneNumber,
  required String email,
  required String password,
  String? businessName,
});

/// Account tab connecting the Customer/Dealer selection screen, Login, Registration, and Profile.
class _AccountTab extends StatelessWidget {
  const _AccountTab({
    required this.currentAccount,
    required this.onLogin,
    required this.onRegister,
    required this.onLogout,
    required this.onToggleDemoApproval,
  });

  final DemoAccount? currentAccount;
  final AccountLoginCallback onLogin;
  final AccountRegisterCallback onRegister;
  final VoidCallback onLogout;
  final VoidCallback onToggleDemoApproval;

  void _openLoginScreen(BuildContext context, AccountRole initialRole) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => LoginScreen(
          initialRole: initialRole,
          onLogin: onLogin,
          onRegister: onRegister,
        ),
      ),
    );
  }

  void _openRegistrationScreen(BuildContext context, AccountRole initialRole) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => RegistrationScreen(
          initialRole: initialRole,
          onRegister: onRegister,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (currentAccount != null) {
      return _AccountProfileView(
        account: currentAccount!,
        onLogout: onLogout,
        onToggleDemoApproval: onToggleDemoApproval,
      );
    }

    return _AccountRoleSelectionView(
      onSelectLoginRole: (role) => _openLoginScreen(context, role),
      onCreateAccountTap: () =>
          _openRegistrationScreen(context, AccountRole.customer),
    );
  }
}

/// Clear 2-option Customer / Dealer selection screen shown in the Account tab when logged out.
class _AccountRoleSelectionView extends StatelessWidget {
  const _AccountRoleSelectionView({
    required this.onSelectLoginRole,
    required this.onCreateAccountTap,
  });

  final ValueChanged<AccountRole> onSelectLoginRole;
  final VoidCallback onCreateAccountTap;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Account Access')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const _AuthHeroCard(
                  badgeText: 'CHOOSE ACCOUNT TYPE',
                  title: 'Sign In to Bhuse Machinary',
                  subtitle:
                      'Select Customer Login for retail pieces or Dealer Login for wholesale bulk packs.',
                  icon: Icons.account_circle_rounded,
                ),
                const SizedBox(height: 18),
                _RoleChoiceCard(
                  title: 'Customer Login',
                  subtitle:
                      'For normal retail buyers • Individual pieces & retail prices',
                  badge: 'RETAIL',
                  icon: Icons.shopping_bag_rounded,
                  accentColor: AppColors.navyBlue,
                  onTap: () => onSelectLoginRole(AccountRole.customer),
                ),
                const SizedBox(height: 12),
                _RoleChoiceCard(
                  title: 'Dealer Login',
                  subtitle:
                      'For wholesale & bulk buyers • Predefined packs & trade prices',
                  badge: 'WHOLESALE',
                  icon: Icons.storefront_rounded,
                  accentColor: AppColors.gold,
                  onTap: () => onSelectLoginRole(AccountRole.dealer),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.borderGrey),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'New to Bhuse Machinary?',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navyBlue,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Register a new Customer or Dealer account. Dealer accounts require admin verification before wholesale ordering unlocks.',
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: AppColors.mutedText,
                        ),
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: onCreateAccountTap,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.navyBlue,
                          side: const BorderSide(color: AppColors.gold),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const Icon(Icons.person_add_alt_1_rounded),
                        label: const Text(
                          'Create Account',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Card representing either Customer Login or Dealer Login.
class _RoleChoiceCard extends StatelessWidget {
  const _RoleChoiceCard({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.icon,
    required this.accentColor,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final String badge;
  final IconData icon;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isGold = accentColor == AppColors.gold;
    return Material(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isGold ? AppColors.gold : AppColors.borderGrey,
              width: isGold ? 1.4 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: isGold ? AppColors.goldSoft : AppColors.lightGrey,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, size: 28, color: AppColors.navyBlue),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navyBlue,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isGold
                                ? AppColors.gold
                                : AppColors.navyBlue,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            badge,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: isGold
                                  ? AppColors.navyBlue
                                  : AppColors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: AppColors.mutedText,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.navyBlue,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Login screen supporting Customer Login and Dealer Login.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.initialRole,
    required this.onLogin,
    required this.onRegister,
  });

  final AccountRole initialRole;
  final AccountLoginCallback onLogin;
  final AccountRegisterCallback onRegister;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _identifierController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  late AccountRole _selectedRole;
  bool _obscurePassword = true;
  String? _authError;

  @override
  void initState() {
    super.initState();
    _selectedRole = widget.initialRole;
  }

  @override
  void dispose() {
    _identifierController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _switchRole(AccountRole role) {
    if (_selectedRole == role) return;
    setState(() {
      _selectedRole = role;
      _authError = null;
    });
  }

  void _fillDemoCredentials({bool pendingDealer = false}) {
    if (_selectedRole == AccountRole.customer) {
      _identifierController.text = 'customer@bhusemachinary.com';
      _passwordController.text = 'demo1234';
    } else if (pendingDealer) {
      _identifierController.text = 'pending@bhusemachinary.com';
      _passwordController.text = 'pending123';
    } else {
      _identifierController.text = 'dealer@bhusemachinary.com';
      _passwordController.text = 'dealer1234';
    }
    if (_authError != null) {
      setState(() => _authError = null);
    }
  }

  void _submitLogin() {
    FocusScope.of(context).unfocus();
    setState(() => _authError = null);

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final error = widget.onLogin(
      selectedRole: _selectedRole,
      identifier: _identifierController.text,
      password: _passwordController.text,
    );

    if (error != null) {
      setState(() => _authError = error);
      return;
    }

    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _openRegistration() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (context) => RegistrationScreen(
          initialRole: _selectedRole,
          onRegister: widget.onRegister,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDealer = _selectedRole == AccountRole.dealer;

    return Scaffold(
      appBar: AppBar(
        title: Text(isDealer ? 'Dealer Login' : 'Customer Login'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _AuthHeroCard(
                    badgeText: isDealer ? 'DEALER LOGIN' : 'CUSTOMER LOGIN',
                    title: isDealer
                        ? 'Wholesale Dealer Portal'
                        : 'Retail Customer Sign In',
                    subtitle: isDealer
                        ? 'Access bulk pack pricing, MOQ rules, and trade orders.'
                        : 'Browse hardware and buy individual pieces at retail prices.',
                    icon: isDealer
                        ? Icons.storefront_rounded
                        : Icons.lock_person_rounded,
                  ),
                  const SizedBox(height: 16),

                  // Clear 2-option role selector (Customer vs Dealer only)
                  _RoleSegmentedToggle(
                    selectedRole: _selectedRole,
                    onChanged: _switchRole,
                  ),
                  const SizedBox(height: 16),

                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.borderGrey),
                    ),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            isDealer ? 'Dealer Sign In' : 'Customer Sign In',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: AppColors.navyBlue,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Enter your email or 10-digit mobile number',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.mutedText,
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (_authError != null) ...[
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.errorBg,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFFECACA),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.error_outline_rounded,
                                    color: AppColors.errorRed,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      _authError!,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        color: AppColors.errorRed,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                          ],
                          TextFormField(
                            controller: _identifierController,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            decoration: _buildAuthInputDecoration(
                              labelText: 'Email or Mobile Number',
                              hintText: isDealer
                                  ? 'dealer@bhusemachinary.com or 9822001122'
                                  : 'customer@bhusemachinary.com or 9876543210',
                              prefixIcon: Icons.alternate_email_rounded,
                            ),
                            validator: (value) {
                              final text = value?.trim() ?? '';
                              if (text.isEmpty) {
                                return 'Please enter your email or mobile number';
                              }
                              if (text.contains('@')) {
                                if (!_isValidEmail(text)) {
                                  return 'Please enter a valid email address';
                                }
                              } else if (!_isValidPhone(text)) {
                                return 'Enter a valid email or 10-digit mobile number';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _passwordController,
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _submitLogin(),
                            decoration: _buildAuthInputDecoration(
                              labelText: 'Password',
                              hintText: 'Enter your password',
                              prefixIcon: Icons.lock_outline_rounded,
                              suffixIcon: IconButton(
                                onPressed: () {
                                  setState(() {
                                    _obscurePassword = !_obscurePassword;
                                  });
                                },
                                tooltip: _obscurePassword
                                    ? 'Show password'
                                    : 'Hide password',
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  color: AppColors.mutedText,
                                ),
                              ),
                            ),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Please enter your password';
                              }
                              if (value.length < 6) {
                                return 'Password must be at least 6 characters';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),

                          // Local demo quick-fill helper for Customer or Dealer testing
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.goldSoft,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: AppColors.gold.withValues(alpha: 0.5),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isDealer
                                      ? 'Demo Dealer Accounts:'
                                      : 'Demo Customer Account:',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.navyBlue,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  isDealer
                                      ? 'Approved: dealer@bhusemachinary.com / dealer1234\nPending: pending@bhusemachinary.com / pending123'
                                      : 'customer@bhusemachinary.com / demo1234',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    height: 1.35,
                                    color: AppColors.navyBlue,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    ActionChip(
                                      onPressed: () => _fillDemoCredentials(),
                                      backgroundColor: AppColors.white,
                                      side: const BorderSide(
                                        color: AppColors.gold,
                                      ),
                                      label: Text(
                                        isDealer
                                            ? 'Fill Approved Dealer'
                                            : 'Fill Demo Customer',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.navyBlue,
                                        ),
                                      ),
                                    ),
                                    if (isDealer)
                                      ActionChip(
                                        onPressed: () => _fillDemoCredentials(
                                          pendingDealer: true,
                                        ),
                                        backgroundColor: AppColors.white,
                                        side: const BorderSide(
                                          color: AppColors.borderGrey,
                                        ),
                                        label: const Text(
                                          'Fill Pending Dealer',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.navyBlue,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                          FilledButton(
                            onPressed: _submitLogin,
                            style: FilledButton.styleFrom(
                              backgroundColor: isDealer
                                  ? AppColors.gold
                                  : AppColors.navyBlue,
                              foregroundColor: isDealer
                                  ? AppColors.navyBlue
                                  : AppColors.white,
                              padding: const EdgeInsets.symmetric(vertical: 15),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text(
                              isDealer ? 'Login as Dealer' : 'Login as Customer',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _openRegistration,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.navyBlue,
                              side: const BorderSide(color: AppColors.gold),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(
                              Icons.person_add_alt_1_rounded,
                              size: 20,
                            ),
                            label: const Text(
                              'Create Account',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Registration screen allowing users to register as either Customer or Dealer.
class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({
    super.key,
    required this.initialRole,
    required this.onRegister,
  });

  final AccountRole initialRole;
  final AccountRegisterCallback onRegister;

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _businessNameController = TextEditingController();
  final TextEditingController _mobileController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  late AccountRole _selectedRole;
  bool _obscurePassword = true;
  String? _registrationError;

  @override
  void initState() {
    super.initState();
    _selectedRole = widget.initialRole;
  }

  @override
  void dispose() {
    _fullNameController.dispose();
    _businessNameController.dispose();
    _mobileController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _submitRegistration() {
    FocusScope.of(context).unfocus();
    setState(() => _registrationError = null);

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final error = widget.onRegister(
      role: _selectedRole,
      fullName: _fullNameController.text,
      businessName: _businessNameController.text,
      phoneNumber: _mobileController.text,
      email: _emailController.text,
      password: _passwordController.text,
    );

    if (error != null) {
      setState(() => _registrationError = error);
      return;
    }

    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final isDealer = _selectedRole == AccountRole.dealer;

    return Scaffold(
      appBar: AppBar(title: const Text('Create Account')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _AuthHeroCard(
                    badgeText: isDealer ? 'NEW DEALER' : 'NEW CUSTOMER',
                    title: isDealer
                        ? 'Register Dealer Account'
                        : 'Register Customer Account',
                    subtitle: isDealer
                        ? 'New dealer accounts require admin approval before wholesale ordering is enabled.'
                        : 'Shop individual tools and hardware with retail pricing.',
                    icon: isDealer
                        ? Icons.storefront_rounded
                        : Icons.person_add_rounded,
                  ),
                  const SizedBox(height: 16),

                  // Clear 2-option role selector (Customer vs Dealer only)
                  _RoleSegmentedToggle(
                    selectedRole: _selectedRole,
                    onChanged: (role) {
                      setState(() {
                        _selectedRole = role;
                        _registrationError = null;
                      });
                    },
                  ),
                  const SizedBox(height: 16),

                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.borderGrey),
                    ),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Registration Details',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: AppColors.navyBlue,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            isDealer
                                ? 'Dealer status starts as Pending Admin Approval'
                                : 'All fields below are required',
                            style: TextStyle(
                              fontSize: 13,
                              color: isDealer
                                  ? AppColors.warningAmber
                                  : AppColors.mutedText,
                              fontWeight:
                                  isDealer ? FontWeight.w600 : FontWeight.w400,
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (_registrationError != null) ...[
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.errorBg,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFFECACA),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.error_outline_rounded,
                                    color: AppColors.errorRed,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      _registrationError!,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        color: AppColors.errorRed,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                          ],
                          TextFormField(
                            controller: _fullNameController,
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.next,
                            decoration: _buildAuthInputDecoration(
                              labelText: 'Full Name',
                              hintText: 'Enter your full name',
                              prefixIcon: Icons.person_outline_rounded,
                            ),
                            validator: (value) {
                              final text = value?.trim() ?? '';
                              if (text.isEmpty) {
                                return 'Please enter your full name';
                              }
                              if (text.length < 2) {
                                return 'Name must be at least 2 characters';
                              }
                              return null;
                            },
                          ),
                          if (isDealer) ...[
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _businessNameController,
                              textCapitalization: TextCapitalization.words,
                              textInputAction: TextInputAction.next,
                              decoration: _buildAuthInputDecoration(
                                labelText: 'Shop / Business Name',
                                hintText: 'e.g. Shree Ganesh Hardware',
                                prefixIcon: Icons.storefront_outlined,
                              ),
                              validator: (value) {
                                if (!isDealer) return null;
                                final text = value?.trim() ?? '';
                                if (text.isEmpty) {
                                  return 'Please enter your shop or business name';
                                }
                                return null;
                              },
                            ),
                          ],
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _mobileController,
                            keyboardType: TextInputType.phone,
                            textInputAction: TextInputAction.next,
                            decoration: _buildAuthInputDecoration(
                              labelText: 'Mobile Number',
                              hintText: '10-digit mobile number',
                              prefixIcon: Icons.phone_outlined,
                            ),
                            validator: (value) {
                              final text = value?.trim() ?? '';
                              if (text.isEmpty) {
                                return 'Please enter your mobile number';
                              }
                              if (!_isValidPhone(text)) {
                                return 'Please enter a valid 10-digit mobile number';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            decoration: _buildAuthInputDecoration(
                              labelText: 'Email Address',
                              hintText: 'you@example.com',
                              prefixIcon: Icons.email_outlined,
                            ),
                            validator: (value) {
                              final text = value?.trim() ?? '';
                              if (text.isEmpty) {
                                return 'Please enter your email address';
                              }
                              if (!_isValidEmail(text)) {
                                return 'Please enter a valid email address';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _passwordController,
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _submitRegistration(),
                            decoration: _buildAuthInputDecoration(
                              labelText: 'Password',
                              hintText: 'Minimum 6 characters',
                              prefixIcon: Icons.lock_outline_rounded,
                              suffixIcon: IconButton(
                                onPressed: () {
                                  setState(() {
                                    _obscurePassword = !_obscurePassword;
                                  });
                                },
                                tooltip: _obscurePassword
                                    ? 'Show password'
                                    : 'Hide password',
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  color: AppColors.mutedText,
                                ),
                              ),
                            ),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Please create a password';
                              }
                              if (value.length < 6) {
                                return 'Password must be at least 6 characters';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: _submitRegistration,
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.gold,
                              foregroundColor: AppColors.navyBlue,
                              padding: const EdgeInsets.symmetric(vertical: 15),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text(
                              isDealer
                                  ? 'Register Dealer Account'
                                  : 'Create Customer Account',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Text(
                                'Already have an account?',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: AppColors.mutedText,
                                ),
                              ),
                              TextButton(
                                onPressed: () => Navigator.of(context).pop(),
                                child: const Text(
                                  'Back to Login',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navyBlue,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 2-option segmented toggle restricted strictly to Customer and Dealer.
class _RoleSegmentedToggle extends StatelessWidget {
  const _RoleSegmentedToggle({
    required this.selectedRole,
    required this.onChanged,
  });

  final AccountRole selectedRole;
  final ValueChanged<AccountRole> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderGrey),
      ),
      child: Row(
        children: [
          Expanded(
            child: _RoleToggleOption(
              label: 'Customer',
              icon: Icons.shopping_bag_outlined,
              isSelected: selectedRole == AccountRole.customer,
              onTap: () => onChanged(AccountRole.customer),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _RoleToggleOption(
              label: 'Dealer',
              icon: Icons.storefront_outlined,
              isSelected: selectedRole == AccountRole.dealer,
              onTap: () => onChanged(AccountRole.dealer),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoleToggleOption extends StatelessWidget {
  const _RoleToggleOption({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isSelected ? AppColors.navyBlue : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: isSelected ? AppColors.gold : AppColors.mutedText,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: isSelected ? AppColors.white : AppColors.navyBlue,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Logged-in Customer or Dealer profile screen with approval status & logout.
class _AccountProfileView extends StatelessWidget {
  const _AccountProfileView({
    required this.account,
    required this.onLogout,
    required this.onToggleDemoApproval,
  });

  final DemoAccount account;
  final VoidCallback onLogout;
  final VoidCallback onToggleDemoApproval;

  String get _initials {
    final parts = account.fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'BM';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  void _showDemoNotice(BuildContext context, String featureTitle) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('$featureTitle is available in demo preview.'),
          backgroundColor: AppColors.navyBlue,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final isDealer = account.isDealer;
    final isApprovedDealer = account.isApprovedDealer;

    return Scaffold(
      appBar: AppBar(title: const Text('My Profile')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Profile hero card
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppColors.navyBlue, AppColors.navyDark],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 30,
                        backgroundColor: AppColors.gold,
                        child: Text(
                          _initials,
                          style: const TextStyle(
                            color: AppColors.navyBlue,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              account.fullName,
                              style: const TextStyle(
                                color: AppColors.white,
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (account.businessName != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                account.businessName!,
                                style: const TextStyle(
                                  color: Color(0xFFD0D9E6),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.gold.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    isDealer
                                        ? 'Dealer Account'
                                        : 'Customer Account',
                                    style: const TextStyle(
                                      color: AppColors.gold,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (isDealer)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isApprovedDealer
                                          ? AppColors.successGreen
                                          : AppColors.warningAmber,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      isApprovedDealer
                                          ? 'Approved'
                                          : 'Pending Approval',
                                      style: const TextStyle(
                                        color: AppColors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Dealer verification & local demo admin simulation card
                if (isDealer) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isApprovedDealer
                          ? const Color(0xFFF0FDF4)
                          : AppColors.warningBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: isApprovedDealer
                            ? const Color(0xFF86EFAC)
                            : AppColors.gold,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              isApprovedDealer
                                  ? Icons.verified_rounded
                                  : Icons.hourglass_top_rounded,
                              color: isApprovedDealer
                                  ? AppColors.successGreen
                                  : AppColors.warningAmber,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                isApprovedDealer
                                    ? 'Wholesale Ordering Unlocked'
                                    : 'Admin Verification Required',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.navyBlue,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          isApprovedDealer
                              ? 'Your dealer account is verified. You can view wholesale pack prices and order bulk packs.'
                              : 'Your dealer account is pending admin verification. Wholesale pricing and bulk ordering remain disabled until approved.',
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: AppColors.navyBlue,
                          ),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: onToggleDemoApproval,
                          style: OutlinedButton.styleFrom(
                            backgroundColor: AppColors.white,
                            foregroundColor: AppColors.navyBlue,
                            side: const BorderSide(color: AppColors.navyBlue),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: Icon(
                            isApprovedDealer
                                ? Icons.undo_rounded
                                : Icons.admin_panel_settings_rounded,
                            size: 18,
                          ),
                          label: Text(
                            isApprovedDealer
                                ? 'Demo: Revert to Pending Approval'
                                : 'Demo Admin: Approve Dealer Now',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),

                // Account details card
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.borderGrey),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isDealer ? 'Dealer Details' : 'Customer Details',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navyBlue,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _ProfileDetailRow(
                        icon: Icons.person_outline_rounded,
                        label: 'Full Name',
                        value: account.fullName,
                      ),
                      if (account.businessName != null) ...[
                        const Divider(height: 20, color: AppColors.borderGrey),
                        _ProfileDetailRow(
                          icon: Icons.storefront_outlined,
                          label: 'Business Name',
                          value: account.businessName!,
                        ),
                      ],
                      const Divider(height: 20, color: AppColors.borderGrey),
                      _ProfileDetailRow(
                        icon: Icons.email_outlined,
                        label: 'Email Address',
                        value: account.email,
                      ),
                      const Divider(height: 20, color: AppColors.borderGrey),
                      _ProfileDetailRow(
                        icon: Icons.phone_outlined,
                        label: 'Phone Number',
                        value: account.phoneNumber,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _AccountOptionTile(
                  icon: Icons.receipt_long_rounded,
                  title: isDealer ? 'Wholesale Orders' : 'Order History',
                  subtitle: isDealer
                      ? 'Track bulk pack orders & dealer invoices'
                      : 'Track past hardware & machinery purchases',
                  onTap: () => _showDemoNotice(
                    context,
                    isDealer ? 'Wholesale Orders' : 'Order History',
                  ),
                ),
                const SizedBox(height: 10),
                _AccountOptionTile(
                  icon: Icons.location_on_outlined,
                  title: 'Delivery Addresses',
                  subtitle: 'Manage workshop & site delivery locations',
                  onTap: () => _showDemoNotice(context, 'Delivery Addresses'),
                ),
                const SizedBox(height: 10),
                _AccountOptionTile(
                  icon: Icons.support_agent_rounded,
                  title: 'Store Support',
                  subtitle: 'Get help with tool specs and bulk orders',
                  onTap: () => _showDemoNotice(context, 'Store Support'),
                ),
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  onPressed: onLogout,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.errorRed,
                    side: const BorderSide(color: Color(0xFFFCA5A5)),
                    backgroundColor: AppColors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text(
                    'Logout',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared navy-and-gold banner card used on Login, Role Selection, and Registration screens.
class _AuthHeroCard extends StatelessWidget {
  const _AuthHeroCard({
    required this.badgeText,
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final String badgeText;
  final String title;
  final String subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.navyBlue, AppColors.navyDark],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.gold.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: AppColors.gold.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Text(
                    badgeText,
                    style: const TextStyle(
                      color: AppColors.gold,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: Color(0xFFD0D9E6),
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.white.withValues(alpha: 0.08),
              shape: BoxShape.circle,
              border: Border.all(
                color: AppColors.gold.withValues(alpha: 0.4),
              ),
            ),
            child: Icon(icon, size: 28, color: AppColors.gold),
          ),
        ],
      ),
    );
  }
}

/// Clean labeled detail row for the customer/dealer profile card.
class _ProfileDetailRow extends StatelessWidget {
  const _ProfileDetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: AppColors.lightGrey,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 20, color: AppColors.navyBlue),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.mutedText,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navyBlue,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AccountOptionTile extends StatelessWidget {
  const _AccountOptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      tileColor: AppColors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.borderGrey),
      ),
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: AppColors.lightGrey,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: AppColors.navyBlue),
      ),
      title: Text(
        title,
        style: const TextStyle(
          fontWeight: FontWeight.w700,
          color: AppColors.navyBlue,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(fontSize: 12.5, color: AppColors.mutedText),
      ),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        color: AppColors.mutedText,
      ),
    );
  }
}

/// Shared InputDecoration for Login and Registration form fields.
InputDecoration _buildAuthInputDecoration({
  required String labelText,
  required String hintText,
  required IconData prefixIcon,
  Widget? suffixIcon,
}) {
  return InputDecoration(
    labelText: labelText,
    hintText: hintText,
    hintStyle: const TextStyle(color: AppColors.mutedText, fontSize: 13.5),
    prefixIcon: Icon(prefixIcon, color: AppColors.navyBlue),
    suffixIcon: suffixIcon,
    filled: true,
    fillColor: AppColors.lightGrey,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.borderGrey),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.borderGrey),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.navyBlue, width: 1.5),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.errorRed),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.errorRed, width: 1.5),
    ),
  );
}

/// Validates standard email address format.
bool _isValidEmail(String value) {
  final emailPattern = RegExp(r'^[\w\.\-+]+@[\w\-]+\.[A-Za-z]{2,}$');
  return emailPattern.hasMatch(value.trim());
}

/// Strips common separators/country code prefix and returns digits if valid length.
String _normalizePhone(String value) {
  var digits = value.replaceAll(RegExp(r'[\s\-\(\)]'), '');
  if (digits.startsWith('+91') && digits.length == 13) {
    digits = digits.substring(3);
  }
  return digits;
}

/// Validates a 10-digit mobile number.
bool _isValidPhone(String value) {
  final normalized = _normalizePhone(value);
  return RegExp(r'^[0-9]{10}$').hasMatch(normalized);
}

/// Formats a numeric price cleanly with comma separators.
String _formatPrice(double price) {
  final whole = price.round().toString();
  final buffer = StringBuffer();
  for (int i = 0; i < whole.length; i++) {
    final reverseIndex = whole.length - i;
    if (i > 0 && reverseIndex % 3 == 0) {
      buffer.write(',');
    }
    buffer.write(whole[i]);
  }
  return '₹$buffer';
}
