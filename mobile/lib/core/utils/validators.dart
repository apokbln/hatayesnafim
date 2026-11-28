/// TextFormField doğrulayıcıları (Supabase RPC / Edge Function kurallarıyla aynı)
class Validators {
  Validators._();

  static String? Function(String?) required([String message = 'Bu alan zorunludur']) =>
      (v) => (v == null || v.trim().isEmpty) ? message : null;

  static String? Function(String?) minLength(int n, String fieldName) => (v) {
        final t = v?.trim() ?? '';
        if (t.isEmpty) return '$fieldName zorunludur';
        if (t.length < n) return '$fieldName en az $n karakter olmalı';
        return null;
      };

  static String? email(String? v) {
    final t = v?.trim() ?? '';
    if (t.isEmpty) return 'E-posta zorunludur';
    if (!RegExp(r'^\S+@\S+\.\S+$').hasMatch(t)) return 'Geçerli bir e-posta girin';
    return null;
  }

  static String? password(String? v) {
    if (v == null || v.isEmpty) return 'Şifre zorunludur';
    if (v.length < 8) return 'Şifre en az 8 karakter olmalı';
    return null;
  }

  static String _strip(String s) => s.replaceAll(RegExp(r'[\s()-]'), '');

  static String? mobilePhone(String? v, {bool optional = false}) {
    final t = _strip(v ?? '');
    if (t.isEmpty) return optional ? null : 'Cep telefonu zorunludur';
    if (!RegExp(r'^(\+90|0)?5\d{9}$').hasMatch(t)) return 'Geçerli bir cep telefonu girin (05XX XXX XX XX)';
    return null;
  }

  static String? businessPhone(String? v, {bool optional = false}) {
    final t = _strip(v ?? '');
    if (t.isEmpty) return optional ? null : 'Telefon zorunludur';
    if (!RegExp(r'^(\+90|0)?[2-5]\d{9}$').hasMatch(t)) return 'Geçerli bir telefon numarası girin';
    return null;
  }
}
