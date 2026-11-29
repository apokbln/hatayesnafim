import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/common.dart';

String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

/// WhatsApp için uluslararası format: 05321234567 → 905321234567
String toWhatsAppNumber(String phone) {
  var d = _digits(phone);
  if (d.startsWith('0')) d = '9$d';
  if (d.length == 10) d = '90$d';
  return d;
}

Future<void> callPhone(BuildContext context, String phone) async {
  final ok = await _launch(Uri(scheme: 'tel', path: _digits(phone)));
  if (!ok && context.mounted) showSnack(context, 'Arama başlatılamadı', error: true);
}

Future<void> openWhatsApp(BuildContext context, String phone, {String? text}) async {
  final query = text == null ? '' : '?text=${Uri.encodeComponent(text)}';
  final ok = await _launch(Uri.parse('https://wa.me/${toWhatsAppNumber(phone)}$query'));
  if (!ok && context.mounted) showSnack(context, 'WhatsApp açılamadı', error: true);
}

Future<void> sendEmail(BuildContext context, String email) async {
  final ok = await _launch(Uri(scheme: 'mailto', path: email));
  if (!ok && context.mounted) showSnack(context, 'E-posta uygulaması açılamadı', error: true);
}

/// Yol tarifi: cihazdaki harita uygulaması (Google Haritalar / Apple Haritalar). Ücretsiz, API anahtarı gerekmez.
Future<void> openDirections(BuildContext context, double lat, double lng, {String? label}) async {
  final dest = '$lat,$lng';
  final apple = Theme.of(context).platform == TargetPlatform.iOS;
  final uri =
      apple
          ? Uri.parse('https://maps.apple.com/?daddr=$dest${label == null ? '' : '&q=${Uri.encodeComponent(label)}'}')
          : Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$dest');
  final ok = await _launch(uri);
  if (!ok && context.mounted) showSnack(context, 'Harita uygulaması açılamadı', error: true);
}

Future<bool> _launch(Uri uri) async {
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}
