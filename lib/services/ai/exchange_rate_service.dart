import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../ai/bill_info.dart';
import '../system/logger_service.dart';

/// 外币 → 人民币；失败保留原金额。
class ExchangeRateService {
  ExchangeRateService({http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final http.Client _http;
  final Map<String, _CachedRate> _cache = {};

  static const _ttl = Duration(hours: 1);

  Future<List<BillInfo>> convertAllToCny(List<BillInfo> bills) async {
    if (bills.isEmpty) return bills;
    final out = <BillInfo>[];
    for (final bill in bills) {
      out.add(await convertToCny(bill));
    }
    return out;
  }

  Future<BillInfo> convertToCny(BillInfo bill) async {
    final code = normalize(bill.currency);
    if (code == null || code == 'CNY') {
      return bill.currency == null || bill.currency == 'CNY'
          ? bill
          : bill.copyWith(currency: 'CNY');
    }
    final amount = bill.amount;
    if (amount == null || amount <= 0) return bill;

    final rate = await rateToCny(code);
    if (rate == null || rate <= 0) {
      logger.warning('AI', '汇率获取失败 currency=$code，保留原金额');
      return bill;
    }
    final cny = _round2(amount * rate);
    logger.info('AI', '汇率换算 $amount $code × $rate → $cny CNY');
    return bill.copyWith(amount: cny, currency: 'CNY');
  }

  /// 1 [code] = ? CNY；失败返回 null。
  Future<double?> rateToCny(String code) async {
    final normalized = normalize(code);
    if (normalized == null || normalized == 'CNY') return 1.0;

    final cached = _cache[normalized];
    if (cached != null &&
        DateTime.now().difference(cached.at) < _ttl) {
      return cached.rate;
    }

    final rate = await _fetchRate(normalized) ?? await _fetchRateFallback(normalized);
    if (rate != null && rate > 0) {
      _cache[normalized] = _CachedRate(rate, DateTime.now());
    }
    return rate;
  }

  Future<double?> _fetchRate(String code) async {
    final lower = code.toLowerCase();
    final uri = Uri.parse(
      'https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/$lower.min.json',
    );
    try {
      final res = await _http.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final json = jsonDecode(res.body);
      if (json is! Map) return null;
      final block = json[lower];
      if (block is! Map) return null;
      final cny = block['cny'];
      if (cny is num) return cny.toDouble();
      return double.tryParse('$cny');
    } catch (e) {
      logger.warning('AI', '汇率主源失败 currency=$code: $e');
      return null;
    }
  }

  Future<double?> _fetchRateFallback(String code) async {
    final uri = Uri.parse('https://open.er-api.com/v6/latest/$code');
    try {
      final res = await _http.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final json = jsonDecode(res.body);
      if (json is! Map) return null;
      if (json['result'] != 'success') return null;
      final rates = json['rates'];
      if (rates is! Map) return null;
      final cny = rates['CNY'];
      if (cny is num) return cny.toDouble();
      return double.tryParse('$cny');
    } catch (e) {
      logger.warning('AI', '汇率备用源失败 currency=$code: $e');
      return null;
    }
  }

  /// 归一化为 ISO 码；无法识别返回 null（视为人民币）。
  static String? normalize(String? raw) {
    if (raw == null) return null;
    final s = raw.trim();
    if (s.isEmpty) return null;
    final upper = s.toUpperCase();

    const aliases = <String, String>{
      'CNY': 'CNY',
      'RMB': 'CNY',
      '¥': 'CNY',
      '￥': 'CNY',
      '人民币': 'CNY',
      'USD': 'USD',
      'US\$': 'USD',
      '\$': 'USD',
      '美元': 'USD',
      'HKD': 'HKD',
      'HK\$': 'HKD',
      '港币': 'HKD',
      '港元': 'HKD',
      'JPY': 'JPY',
      '円': 'JPY',
      '日元': 'JPY',
      'EUR': 'EUR',
      '€': 'EUR',
      '欧元': 'EUR',
      'GBP': 'GBP',
      '£': 'GBP',
      '英镑': 'GBP',
      'TWD': 'TWD',
      'NT\$': 'TWD',
      '新台币': 'TWD',
      'KRW': 'KRW',
      '韩元': 'KRW',
      'SGD': 'SGD',
      '新加坡元': 'SGD',
      'AUD': 'AUD',
      '澳元': 'AUD',
      'CAD': 'CAD',
      '加元': 'CAD',
      'MOP': 'MOP',
      '澳门元': 'MOP',
      'THB': 'THB',
      '泰铢': 'THB',
    };
    final mapped = aliases[upper] ?? aliases[s];
    if (mapped != null) return mapped;
    if (RegExp(r'^[A-Z]{3}$').hasMatch(upper)) return upper;
    return null;
  }

  static double _round2(double v) => (v * 100).round() / 100;
}

class _CachedRate {
  const _CachedRate(this.rate, this.at);
  final double rate;
  final DateTime at;
}
