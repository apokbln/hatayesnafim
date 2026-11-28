// Firebase yapılandırması (proje: hatayesnafim).
// Değerler android/app/google-services.json ve GoogleService-Info.plist dosyalarından alınmıştır.
// Bu anahtarlar gizli değildir; uygulamayı Firebase projesine tanıtır.
// İsterseniz `flutterfire configure --project=hatayesnafim` ile bu dosyayı yeniden üretebilirsiniz.
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;

class DefaultFirebaseOptions {
  DefaultFirebaseOptions._();

  /// Push bildirim yalnızca Android ve iOS'ta kullanılır (web = yönetim paneli). Diğerlerinde null.
  static FirebaseOptions? get currentPlatform {
    if (kIsWeb) return null;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => android,
      TargetPlatform.iOS => ios,
      _ => null,
    };
  }

  static const android = FirebaseOptions(
    apiKey: 'AIzaSyBaQPPQ5Wxi0GXEffBZJKfaxB-HfwPODYk',
    appId: '1:201620245237:android:eb101131f74c21262a93bc',
    messagingSenderId: '201620245237',
    projectId: 'hatayesnafim',
    storageBucket: 'hatayesnafim.firebasestorage.app',
  );

  static const ios = FirebaseOptions(
    apiKey: 'AIzaSyAgkUCyLBZAQRbG4enLiuz7JmlinT67rGo',
    appId: '1:201620245237:ios:0514f7dc91966ec62a93bc',
    messagingSenderId: '201620245237',
    projectId: 'hatayesnafim',
    storageBucket: 'hatayesnafim.firebasestorage.app',
    iosBundleId: 'com.kablantech.hatayesnafim',
  );
}
