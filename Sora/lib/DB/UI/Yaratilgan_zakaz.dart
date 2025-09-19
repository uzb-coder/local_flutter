import 'package:flutter/material.dart';
import '../../Offisant/Controller/usersCOntroller.dart';
import '../Servis/db_helper.dart';
import '../../Kassir/Model/KassirModel.dart';

class MainDashboard extends StatefulWidget {
  const MainDashboard({Key? key}) : super(key: key);

  @override
  _MainDashboardState createState() => _MainDashboardState();
}

class _MainDashboardState extends State<MainDashboard> {
  String selectedTab = 'users'; // Default tab
  List<User> users = [];
  List<Map<String, dynamic>> allOrders = [];
  List<Map<String, dynamic>> openOrders = [];
  List<Map<String, dynamic>> closedOrders = [];
  List<Map<String, dynamic>> paidOrders = [];
  List<Map<String, dynamic>> tables = [];
  List<Map<String, Object?>> categories = [];
  List<Map<String, dynamic>> subcategories = [];
  List<Map<String, dynamic>> foods = [];
  List<Map<String, dynamic>> cancelLogs = [];

  double serviceFee = 0.0;
  final TextEditingController feeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadData();
    _loadServiceFee(); // 🔹 xizmat foizini yuklab olamiz
  }

  Future<void> _loadServiceFee() async {
    final fee = await DBHelper.getServiceFee();
    setState(() {
      serviceFee = fee;
      feeController.text = fee.toString();
    });
  }

  Future<void> _saveServiceFee() async {
    final fee = double.tryParse(feeController.text) ?? 0.0;
    await DBHelper.setServiceFee(fee);
    setState(() {
      serviceFee = fee;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text("Xizmat foizi saqlandi: $fee%")),
    );
  }

  Future<void> _loadData() async {
    try {
      switch (selectedTab) {
        case 'users':
          final userList = await DBHelper.getUsers();
          setState(() {
            users = userList;
          });
          break;
        case 'open_orders':
          final orders = await DBHelper.getOpenOrders();
          setState(() {
            openOrders = orders;
          });
          break;
        case 'closed_orders':
          final orders = await DBHelper.getClosedOrders();
          setState(() {
            closedOrders = orders;
          });
          break;
        case 'payments':
          final orders = await DBHelper.getUnsyncedPaidOrders();
          setState(() {
            paidOrders = orders;
          });
          break;
        case 'tables':
          final tableList = await DBHelper.getTables();
          setState(() {
            tables = tableList;
          });
          break;
        case 'categories':
          final categoryList = await DBHelper.getCategories();
          setState(() {
            categories = categoryList;
          });
          break;
        case 'subcategories':
          final subcategoryList = await DBHelper.getSubcategories();
          setState(() {
            subcategories = subcategoryList;
          });
          break;
        case 'foods':
          final foodList = await DBHelper.getFoods();
          setState(() {
            foods = foodList;
          });
          break;
        case 'cancel_logs':
          final logs = await DBHelper.getUnsyncedCancelLogs();
          setState(() {
            cancelLogs = logs;
          });
          break;
      }
    } catch (e) {
      debugPrint('❌ Ma\'lumotlarni yuklashda xato: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Text('Boshqaruv Paneli'),
            const SizedBox(width: 12),
            // 🔹 Bazadagi qiymatni ko‘rsatish
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                "Xizmat: ${serviceFee.toStringAsFixed(1)}%",
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: Colors.blueAccent,
        actions: [
          SizedBox(
            width: 100,
            child: TextField(
              controller: feeController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: "%",
                contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              ),
              style: const TextStyle(color: Colors.white),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.save),
            onPressed: _saveServiceFee,
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _buildTabButton('users', 'Foydalanuvchilar'),
                _buildTabButton('all_orders', 'Yaratilgan Zakazlar'),
                _buildTabButton('open_orders', 'Ochiq Zakazlar'),
                _buildTabButton('closed_orders', 'Yopilgan Zakazlar'),
                _buildTabButton('payments', 'To\'lovlar'),
                _buildTabButton('tables', 'Stollar'),
                _buildTabButton('categories', 'Kategoriyalar'),
                _buildTabButton('subcategories', 'Subkategoriyalar'),
                _buildTabButton('foods', 'Mahsulotlar'),
                _buildTabButton('cancel_logs', 'Bekor qilinganlar'),
              ],
            ),
          ),
          Expanded(
            child: _buildContent(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _loadData,
        child: const Icon(Icons.refresh),
      ),
    );
  }

  Widget _buildTabButton(String tab, String label) {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: ElevatedButton(
        onPressed: () {
          setState(() {
            selectedTab = tab;
          });
          _loadData();
        },
        style: ElevatedButton.styleFrom(
          backgroundColor: selectedTab == tab ? Colors.blueAccent : Colors.grey,
        ),
        child: Text(label),
      ),
    );
  }

  Widget _buildContent() {
    switch (selectedTab) {
      case 'users':
        return users.isEmpty
            ? const Center(child: Text('Foydalanuvchilar mavjud emas'))
            : ListView.builder(
          itemCount: users.length,
          itemBuilder: (context, index) {
            final user = users[index];
            return Card(
              margin: const EdgeInsets.all(8.0),
              child: ListTile(
                title: Text('Ism: ${user.firstName} ${user.lastName}'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Kod: ${user.userCode}'),
                    Text('Roli: ${user.role}'),
                    Text('Faol: ${user.isActive ? 'Ha' : 'Yo\'q'}'),
                  ],
                ),
              ),
            );
          },
        );
      case 'all_orders':
        return allOrders.isEmpty
            ? const Center(child: Text('Yaratilgan zakazlar mavjud emas'))
            : ListView.builder(
          itemCount: allOrders.length,
          itemBuilder: (context, index) {
            final order = allOrders[index];
            return Card(
              margin: const EdgeInsets.all(8.0),
              child: ListTile(
                title: Text('Zakaz ID: ${order['id']}'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Jadval: ${order['table_id']}'),
                    Text('Umumiy narx: ${order['total_price']}'),
                    Text('Status: ${order['status'] ?? 'pending'}'),
                    Text('Yaratilgan vaqt: ${order['created_at']}'),
                    Text('Elementlar soni: ${order['items'].length}'),
                  ],
                ),
              ),
            );
          },
        );
      case 'open_orders':
        return openOrders.isEmpty
            ? const Center(child: Text('Ochiq zakazlar mavjud emas'))
            : ListView.builder(
          itemCount: openOrders.length,
          itemBuilder: (context, index) {
            final order = openOrders[index];
            return Card(
              margin: const EdgeInsets.all(8.0),
              child: ListTile(
                title: Text('Zakaz ID: ${order['id']}'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Jadval: ${order['table_id']}'),
                    Text('Umumiy narx: ${order['total_price']}'),
                    Text('Status: ${order['status'] ?? 'pending'}'),
                    Text('Elementlar soni: ${order['items'].length}'),
                  ],
                ),
              ),
            );
          },
        );
      case 'closed_orders':
        return closedOrders.isEmpty
            ? const Center(child: Text('Yopilgan zakazlar mavjud emas'))
            : ListView.builder(
          itemCount: closedOrders.length,
          itemBuilder: (context, index) {
            final order = closedOrders[index];
            return Card(
              margin: const EdgeInsets.all(8.0),
              child: ListTile(
                title: Text('Zakaz ID: ${order['id']}'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Jadval: ${order['table_id']}'),
                    Text('Umumiy narx: ${order['total_price']}'),
                    Text('Yopilgan vaqt: ${order['closed_at'] ?? 'N/A'}'),
                    Text('Elementlar soni: ${order['items'].length}'),
                  ],
                ),
              ),
            );
          },
        );
      case 'payments':
        return paidOrders.isEmpty
            ? const Center(child: Text('To\'langan zakazlar mavjud emas'))
            : ListView.builder(
          itemCount: paidOrders.length,
          itemBuilder: (context, index) {
            final order = paidOrders[index];
            return Card(
              margin: const EdgeInsets.all(8.0),
              child: ListTile(
                title: Text('Zakaz ID: ${order['id']}'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('To\'lov usuli: ${order['payment_method'] ?? 'N/A'}'),
                    Text('To\'lov summasi: ${order['payment_amount'] ?? 0}'),
                    Text('Yangilangan vaqt: ${order['updated_at'] ?? 'N/A'}'),
                    Text('Sinxronlashtirilgan: ${order['is_synced_payment'] == 1 ? 'Ha' : 'Yo\'q'}'),
                  ],
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.check),
                  onPressed: () async {
                    await DBHelper.markOrderPaymentSynced(order['id']);
                    _loadData();
                  },
                ),
              ),
            );
          },
        );
      case 'tables':
        return tables.isEmpty
            ? const Center(child: Text('Stollar mavjud emas'))
            : GridView.builder(
          padding: const EdgeInsets.all(8.0),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 8.0,
            mainAxisSpacing: 8.0,
          ),
          itemCount: tables.length,
          itemBuilder: (context, index) {
            final table = tables[index];
            return Card(
              color: table['status'] == 'occupied' ? Colors.red[100] : Colors.green[100],
              child: InkWell(
                onTap: () {
                  // Stol detallarini ko'rish
                },
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('Stol: ${table['name']}'),
                      Text('Holati: ${table['status'] ?? 'bo\'sh'}'),
                      Text('Mehmonlar: ${table['guest_count'] ?? 0}'),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      case 'categories':
        return categories.isEmpty
            ? const Center(child: Text('Kategoriyalar mavjud emas'))
            : ListView.builder(
          itemCount: categories.length,
          itemBuilder: (context, index) {
            final category = categories[index];
            return Card(
              margin: const EdgeInsets.all(8.0),
              child: ListTile(
                title: Text('Nomi: ${category['title']}'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('ID: ${category['id']}'),
                    Text('Printer: ${category['printer_name'] ?? 'N/A'}'),
                  ],
                ),
              ),
            );
          },
        );
      case 'subcategories':
        return subcategories.isEmpty
            ? const Center(child: Text('Subkategoriyalar mavjud emas'))
            : ListView.builder(
          itemCount: subcategories.length,
          itemBuilder: (context, index) {
            final subcategory = subcategories[index];
            return Card(
              margin: const EdgeInsets.all(8.0),
              child: ListTile(
                title: Text('Nomi: ${subcategory['title']}'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('ID: ${subcategory['id']}'),
                    Text('Kategoriya ID: ${subcategory['category_id']}'),
                  ],
                ),
              ),
            );
          },
        );
      case 'foods':
        return foods.isEmpty
            ? const Center(child: Text('Mahsulotlar mavjud emas'))
            : ListView.builder(
          itemCount: foods.length,
          itemBuilder: (context, index) {
            final food = foods[index];
            return Card(
              margin: const EdgeInsets.all(8.0),
              child: ListTile(
                title: Text('Nomi: ${food['name']}'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Narxi: ${food['price']}'),
                    Text('Kategoriya: ${food['category_name'] ?? 'N/A'}'),
                    Text('Soni: ${food['soni'] ?? 0}'),
                  ],
                ),
              ),
            );
          },
        );
      case 'cancel_logs':
        return cancelLogs.isEmpty
            ? const Center(child: Text('Bekor qilingan zakazlar mavjud emas'))
            : ListView.builder(
          itemCount: cancelLogs.length,
          itemBuilder: (context, index) {
            final log = cancelLogs[index];
            return Card(
              margin: const EdgeInsets.all(8.0),
              child: ListTile(
                title: Text('Log ID: ${log['id']}'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Zakaz ID: ${log['order_local_id']}'),
                    Text('Mahsulot ID: ${log['food_id']}'),
                    Text('Soni: ${log['cancel_quantity']}'),
                    Text('Sabab: ${log['reason'] ?? 'N/A'}'),
                    Text('Sinxronlashtirilgan: ${log['is_synced'] == 1 ? 'Ha' : 'Yo\'q'}'),
                  ],
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.check),
                  onPressed: () async {
                    await DBHelper.markCancelLogSynced(log['id']);
                    _loadData();
                  },
                ),
              ),
            );
          },
        );
      default:
        return const Center(child: Text('Ma\'lumotlar topilmadi'));
    }
  }
}