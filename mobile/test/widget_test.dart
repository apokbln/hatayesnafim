import 'package:flutter_test/flutter_test.dart';
import 'package:hatay_esnafim/core/utils/formatters.dart';
import 'package:hatay_esnafim/core/utils/launchers.dart';
import 'package:hatay_esnafim/core/utils/validators.dart';

void main() {
  test('fiyat girişi ayrıştırma', () {
    expect(parsePriceInput('12,50'), 12.5);
    expect(parsePriceInput(' 120 '), 120);
    expect(parsePriceInput(''), isNull);
  });

  test('WhatsApp numarası', () {
    expect(toWhatsAppNumber('0532 123 45 67'), '905321234567');
    expect(toWhatsAppNumber('5321234567'), '905321234567');
  });

  test('telefon doğrulama', () {
    expect(Validators.mobilePhone('0532 123 45 67'), isNull);
    expect(Validators.mobilePhone('0326 212 34 56'), isNotNull);
    expect(Validators.businessPhone('0326 212 34 56'), isNull);
  });
}
