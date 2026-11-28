// Web yönetim paneli (yalnızca admin)
//   Geliştirme (sadece bu bilgisayarda): flutter run -d chrome -t lib/main_admin.dart --web-port 5000 --dart-define-from-file=dev.json
//   Telefondan / canlıda kullanım: flutter build web -t lib/main_admin.dart --base-href /admin/
//     → backend http://<sunucu>:4000/admin adresinde sunar (API adresi otomatik: sayfanın açıldığı sunucu)
import 'app/app.dart';
import 'app/bootstrap.dart';
import 'app/router/admin_router.dart';

void main() => bootstrap(HatayApp(title: 'Hatay Mobil Esnafım · Yönetim', routerProvider: adminRouterProvider));
