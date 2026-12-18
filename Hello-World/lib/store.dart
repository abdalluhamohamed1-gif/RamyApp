import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// عميل مسجل باسمه
class Customer {
  final String id;
  final String name;
  Customer({required this.id, required this.name});

  Map<String, dynamic> toJson() => {'id': id, 'name': name};
  factory Customer.fromJson(Map<String, dynamic> j) =>
      Customer(id: j['id'] as String, name: j['name'] as String);
}

/// حركة مالية: type = 'taken' (أخذ مبلغ) أو 'paid' (دفع مبلغ)
class Transaction {
  final String id;
  final String customerId;
  final String type;
  final double amount;
  final DateTime date;
  final String note;

  Transaction({
    required this.id,
    required this.customerId,
    required this.type,
    required this.amount,
    required this.date,
    this.note = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'customerId': customerId,
        'type': type,
        'amount': amount,
        'date': date.toIso8601String(),
        'note': note,
      };

  factory Transaction.fromJson(Map<String, dynamic> j) => Transaction(
        id: j['id'] as String,
        customerId: j['customerId'] as String,
        type: j['type'] as String,
        amount: (j['amount'] as num).toDouble(),
        date: DateTime.parse(j['date'] as String),
        note: (j['note'] ?? '') as String,
      );
}

/// ملخص مديونية عميل
class DebtReport {
  final Customer customer;
  final double taken;
  final double paid;
  final List<Transaction> transactions;

  DebtReport({
    required this.customer,
    required this.taken,
    required this.paid,
    required this.transactions,
  });

  /// المديونية المتبقية = المأخوذ - المدفوع
  double get balance => taken - paid;
}

/// تخزين محلي على جهاز صاحب العمل
class Store {
  static const _kCustomers = 'customers';
  static const _kTransactions = 'transactions';

  List<Customer> customers = [];
  List<Transaction> transactions = [];

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final c = prefs.getString(_kCustomers);
    final t = prefs.getString(_kTransactions);
    customers = c == null
        ? []
        : (jsonDecode(c) as List)
            .map((e) => Customer.fromJson(e as Map<String, dynamic>))
            .toList();
    transactions = t == null
        ? []
        : (jsonDecode(t) as List)
            .map((e) => Transaction.fromJson(e as Map<String, dynamic>))
            .toList();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _kCustomers, jsonEncode(customers.map((e) => e.toJson()).toList()));
    await prefs.setString(_kTransactions,
        jsonEncode(transactions.map((e) => e.toJson()).toList()));
  }

  Future<Customer> addCustomer(String name) async {
    final c = Customer(
        id: DateTime.now().microsecondsSinceEpoch.toString(), name: name.trim());
    customers.add(c);
    await _save();
    return c;
  }

  Future<void> addTransaction({
    required String customerId,
    required String type,
    required double amount,
    String note = '',
  }) async {
    transactions.add(Transaction(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      customerId: customerId,
      type: type,
      amount: amount,
      date: DateTime.now(),
      note: note,
    ));
    await _save();
  }

  DebtReport reportFor(Customer c) {
    final list = transactions.where((t) => t.customerId == c.id).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    double taken = 0, paid = 0;
    for (final t in list) {
      if (t.type == 'taken') taken += t.amount;
      if (t.type == 'paid') paid += t.amount;
    }
    return DebtReport(
        customer: c, taken: taken, paid: paid, transactions: list);
  }

  List<DebtReport> allReports() => customers.map(reportFor).toList()
    ..sort((a, b) => b.balance.compareTo(a.balance));
}
