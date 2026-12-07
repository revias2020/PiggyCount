import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:piggy_count/ai/bill_info.dart';
import 'package:piggy_count/services/ai/exchange_rate_service.dart';

void main() {
  group('ExchangeRateService.normalize', () {
    test('别名与符号', () {
      expect(ExchangeRateService.normalize('usd'), 'USD');
      expect(ExchangeRateService.normalize('\$'), 'USD');
      expect(ExchangeRateService.normalize('港币'), 'HKD');
      expect(ExchangeRateService.normalize('¥'), 'CNY');
      expect(ExchangeRateService.normalize('RMB'), 'CNY');
      expect(ExchangeRateService.normalize(''), null);
      expect(ExchangeRateService.normalize(null), null);
    });
  });

  group('ExchangeRateService.convertToCny', () {
    test('人民币跳过', () async {
      final fx = ExchangeRateService(
        httpClient: MockClient((_) async => fail('不应请求')),
      );
      final bill = const BillInfo(
        amount: 12.5,
        currency: 'CNY',
        type: BillType.expense,
      );
      final out = await fx.convertToCny(bill);
      expect(out.amount, 12.5);
      expect(out.currency, 'CNY');
    });

    test('外币按汇率换算', () async {
      final fx = ExchangeRateService(
        httpClient: MockClient((req) async {
          expect(req.url.host, 'cdn.jsdelivr.net');
          return http.Response(
            jsonEncode({
              'date': '2026-03-22',
              'usd': {'cny': 7.2},
            }),
            200,
          );
        }),
      );
      final bill = const BillInfo(
        amount: 10,
        currency: 'USD',
        type: BillType.expense,
      );
      final out = await fx.convertToCny(bill);
      expect(out.amount, 72);
      expect(out.currency, 'CNY');
    });

    test('主源失败走备用源', () async {
      var calls = 0;
      final fx = ExchangeRateService(
        httpClient: MockClient((req) async {
          calls++;
          if (req.url.host.contains('jsdelivr')) {
            return http.Response('err', 500);
          }
          return http.Response(
            jsonEncode({
              'result': 'success',
              'base_code': 'HKD',
              'rates': {'CNY': 0.92},
            }),
            200,
          );
        }),
      );
      final out = await fx.convertToCny(
        const BillInfo(amount: 100, currency: 'HKD', type: BillType.expense),
      );
      expect(calls, 2);
      expect(out.amount, 92);
      expect(out.currency, 'CNY');
    });

    test('全部失败保留原金额', () async {
      final fx = ExchangeRateService(
        httpClient: MockClient((_) async => http.Response('err', 500)),
      );
      final out = await fx.convertToCny(
        const BillInfo(amount: 50, currency: 'EUR', type: BillType.expense),
      );
      expect(out.amount, 50);
      expect(out.currency, 'EUR');
    });
  });
}
