#!/usr/bin/env node
/**
 * `flutter create .` sonrası platform dosyalarına gerekli izinleri ekler:
 *  - Android: INTERNET izni + geliştirmede http:// (cleartext) bağlantıya izin
 *  - iOS: Galeriden fotoğraf seçme izni açıklaması
 * Kullanım (mobile klasöründe):  node tool/patch_platforms.js
 */
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..');
let changed = 0;

function patch(file, fn) {
  const full = path.join(root, file);
  if (!fs.existsSync(full)) {
    console.log(`- atlandı (yok): ${file}`);
    return;
  }
  const before = fs.readFileSync(full, 'utf8');
  const after = fn(before);
  if (after !== before) {
    fs.writeFileSync(full, after);
    changed++;
    console.log(`✓ güncellendi: ${file}`);
  } else {
    console.log(`= zaten ayarlı: ${file}`);
  }
}

patch('android/app/src/main/AndroidManifest.xml', (xml) => {
  let out = xml;
  if (!out.includes('android.permission.INTERNET')) {
    out = out.replace(/<application/, '<uses-permission android:name="android.permission.INTERNET"/>\n    <application');
  }
  if (!out.includes('usesCleartextTraffic')) {
    out = out.replace(/<application/, '<application\n        android:usesCleartextTraffic="true"');
  }
  return out;
});

patch('ios/Runner/Info.plist', (plist) => {
  if (plist.includes('NSPhotoLibraryUsageDescription')) return plist;
  return plist.replace(
    /<dict>/,
    `<dict>
	<key>NSPhotoLibraryUsageDescription</key>
	<string>İşletme logosu ve kampanya görseli seçmek için galerinize erişim gerekiyor.</string>
	<key>NSCameraUsageDescription</key>
	<string>Kampanya görseli çekmek için kamera erişimi gerekiyor.</string>`
  );
});

console.log(changed ? '\nPlatform ayarları tamam.' : '\nDeğişiklik gerekmedi.');
