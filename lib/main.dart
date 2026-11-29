import 'package:material_ui/material_ui.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const ProductApp());

// ---------------- MODEL ----------------

class Product {
  final int id;
  final String title, description, image;
  final double price;
  Product({required this.id, required this.title, required this.description, required this.price, required this.image});

  factory Product.fromJson(Map<String, dynamic> j) => Product(
        id: int.tryParse('${j['id']}') ?? 0,
        title: j['title'] ?? '',
        description: j['description'] ?? '',
        price: (j['price'] as num?)?.toDouble() ?? 0,
        image: j['thumbnail'] ?? j['image'] ?? '',
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'title': title, 'description': description, 'price': price, 'thumbnail': image};
}

// ---------------- REST API ----------------

class Api {
  static const base = 'https://dummyjson.com/products';
  static const headers = {'Content-Type': 'application/json'};
  static String _body(Product p) => jsonEncode(p.toJson()..remove('id'));

  static Future<dynamic> _send(Future<http.Response> req) async {
    final r = await req;
    if (r.statusCode != 200 && r.statusCode != 201) throw Exception('Request failed');
    return jsonDecode(r.body);
  }

  static Future<List<Product>> fetch() async =>
      ((await _send(http.get(Uri.parse('$base?limit=30'))))['products'] as List)
          .map((e) => Product.fromJson(e))
          .toList();

  static Future<Product> add(Product p) async =>
      Product.fromJson(await _send(http.post(Uri.parse('$base/add'), headers: headers, body: _body(p))));
  static Future<Product> update(Product p) async =>
      Product.fromJson(await _send(http.put(Uri.parse('$base/${p.id}'), headers: headers, body: _body(p))));
  static Future<void> delete(int id) => _send(http.delete(Uri.parse('$base/$id')));
}

// ---------------- APP ----------------

class ProductApp extends StatelessWidget {
  const ProductApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Product Listing',
        theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo), useMaterial3: true),
        home: const ProductPage(),
      );
}

const _placeholder = SizedBox(width: 70, height: 70, child: Icon(Icons.image_not_supported, size: 35));

class ProductPage extends StatefulWidget {
  const ProductPage({super.key});
  @override
  State<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<ProductPage> {
  final products = <Product>[];
  bool isLoading = true, isRefreshing = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  // ---------- storage ----------

  Future<void> _save() async => (await SharedPreferences.getInstance())
      .setString('saved_products', jsonEncode(products.map((p) => p.toJson()).toList()));

  Future<void> _init() async {
    final saved = (await SharedPreferences.getInstance()).getString('saved_products');
    if (saved != null) products.addAll((jsonDecode(saved) as List).map((e) => Product.fromJson(e)));
    if (mounted) setState(() => isLoading = false);
    await _fetch();
  }

  void _msg(String s) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  // ---------- CRUD ----------

  Future<void> _fetch() async {
    setState(() => isRefreshing = true);
    try {
      final list = await Api.fetch();
      if (!mounted) return;
      setState(() => products..clear()..addAll(list));
      await _save();
    } catch (_) {
      _msg('Could not load API data. Showing saved data.');
    } finally {
      if (mounted) setState(() => isRefreshing = false);
    }
  }

  Future<void> _mutate(Future<Product?> Function() api, String failMsg, void Function(Product?) apply) async {
    Product? r;
    try {
      r = await api();
    } catch (_) {
      _msg(failMsg);
    }
    if (!mounted) return;
    setState(() => apply(r));
    await _save();
  }

  Future<void> _add(Product p) => _mutate(
        () => Api.add(p),
        'API failed. Product saved locally.',
        (r) => products.insert(0, r ?? Product.fromJson({...p.toJson(), 'id': DateTime.now().millisecondsSinceEpoch})),
      );

  Future<void> _update(Product p) => _mutate(
        () => Api.update(p),
        'API failed. Changes saved locally.',
        (r) {
          final i = products.indexWhere((e) => e.id == p.id);
          if (i != -1) products[i] = r ?? p;
        },
      );

  Future<void> _delete(Product p) => _mutate(
        () async {
          await Api.delete(p.id);
          return null;
        },
        'API failed. Product removed locally.',
        (_) => products.removeWhere((e) => e.id == p.id),
      );

  // ---------- dialogs ----------

  Widget _field(TextEditingController c, String label, {int lines = 1, bool number = false}) => TextField(
        controller: c,
        maxLines: lines,
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
        decoration: InputDecoration(labelText: label),
      );

  void _showProductDialog([Product? product]) {
    final title = TextEditingController(text: product?.title);
    final desc = TextEditingController(text: product?.description);
    final price = TextEditingController(text: product?.price.toString());
    final image = TextEditingController(text: product?.image);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(product == null ? 'Add Product' : 'Edit Product'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _field(title, 'Product Name'),
            _field(desc, 'Description', lines: 3),
            _field(price, 'Price', number: true),
            _field(image, 'Image URL (optional)'),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              final value = double.tryParse(price.text.trim());
              if (title.text.trim().isEmpty || value == null || value < 0) {
                _msg('Enter a valid name and price');
                return;
              }
              final p = Product(
                id: product?.id ?? 0,
                title: title.text.trim(),
                description: desc.text.trim(),
                price: value,
                image: image.text.trim(),
              );
              Navigator.pop(ctx);
              product == null ? _add(p) : _update(p);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ).then((_) => [title, desc, price, image].forEach((c) => c.dispose()));
  }

  void _confirmDelete(Product p) => showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Delete Product'),
          content: Text('Do you want to delete "${p.title}"?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _delete(p);
              },
              child: const Text('Delete', style: TextStyle(color: Colors.red)),
            ),
          ],
        ),
      );

  // ---------- UI ----------

  Widget _productCard(Product p) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: ListTile(
          contentPadding: const EdgeInsets.all(10),
          isThreeLine: true,
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: p.image.isEmpty
                ? _placeholder
                : Image.network(p.image,
                    width: 70, height: 70, fit: BoxFit.cover, errorBuilder: (_, __, ___) => _placeholder),
          ),
          title: Text(p.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.description, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 4),
            Text('\$${p.price.toStringAsFixed(2)}',
                style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 16)),
          ]),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(onPressed: () => _showProductDialog(p), icon: const Icon(Icons.edit, color: Colors.blue)),
            IconButton(onPressed: () => _confirmDelete(p), icon: const Icon(Icons.delete, color: Colors.red)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Product Listing', style: TextStyle(fontWeight: FontWeight.bold)),
          actions: [IconButton(onPressed: _fetch, icon: const Icon(Icons.refresh), tooltip: 'Refresh')],
        ),
        body: isLoading
            ? const Center(child: CircularProgressIndicator())
            : Column(children: [
                if (isRefreshing) const LinearProgressIndicator(),
                Expanded(
                  child: products.isEmpty
                      ? const Center(
                          child: Text('No products found.\nTap + to add a product.',
                              textAlign: TextAlign.center, style: TextStyle(fontSize: 18)),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: products.length,
                          itemBuilder: (_, i) => _productCard(products[i]),
                        ),
                ),
              ]),
        floatingActionButton:
            FloatingActionButton(onPressed: () => _showProductDialog(), child: const Icon(Icons.add)),
      );
}