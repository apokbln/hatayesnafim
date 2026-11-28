// Web yönetim paneli (yalnızca admin)
//   Geliştirme: flutter run -d chrome -t lib/main_admin.dart --web-port 5000
//   Canlı:      flutter build web -t lib/main_admin.dart --release
//     → build/web klasörünü herhangi bir statik barındırmaya yükleyin (Firebase Hosting, Netlify, Vercel...).
//       Veriler doğrudan Supabase'ten gelir; ayrı bir API sunucusu gerekmez.
import 'app/app.dart';
import 'app/bootstrap.dart';
import 'app/router/admin_router.dart';

void main() => bootstrap(HatayApp(title: 'Hatay Mobil Esnafım · Yönetim', routerProvider: adminRouterProvider));
