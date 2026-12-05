%global debug_package %{nil}
%global _build_id_links none
%global __strip /bin/true
%global pixez_libdir /usr/libexec/pixez
%global __provides_exclude_from ^/usr/libexec/pixez/.*\.so.*$
%global __requires_exclude ^(libflutter_linux_gtk|libapp|libcnativeapi|librhttp|libsqlite3|lib.*_plugin|libdartjni|libjvm)\.so.*$

Name:           pixez
Version:        %{_pixez_version}
Release:        %{?_pixez_release}%{!?_pixez_release:1}%{?dist}
Summary:        Pixiv third-party client written in Flutter
License:        GPL-3.0-only
URL:            https://github.com/Notsfsssf/pixez-flutter
ExclusiveArch:  x86_64
Requires:       gtk3
Requires:       webkit2gtk4.1
Requires:       libayatana-appindicator-gtk3
Requires:       hicolor-icon-theme

%description
Pixiv third-party desktop client written in Flutter for Fedora Linux.

%prep

%build

%install
rm -rf %{buildroot}
install -d -m 0755 %{buildroot}%{pixez_libdir}
cp -a %{_bundle_dir}/. %{buildroot}%{pixez_libdir}/
rm -f %{buildroot}%{pixez_libdir}/lib/libdartjni.so
for so in %{buildroot}%{pixez_libdir}/lib/lib*_plugin.so; do
  if [ -f "$so" ]; then
    patchelf --set-rpath '$ORIGIN' "$so"
  fi
done
chmod 0755 %{buildroot}%{pixez_libdir}/pixez

install -d -m 0755 %{buildroot}/usr/bin
ln -s ../libexec/pixez/pixez %{buildroot}/usr/bin/pixez

install -D -m 0644 %{_packaging_dir}/com.perol.pixez.desktop \
  %{buildroot}/usr/share/applications/com.perol.pixez.desktop
install -D -m 0644 %{_icon_file} \
  %{buildroot}/usr/share/icons/hicolor/256x256/apps/pixez.png
install -D -m 0644 %{_license_file} \
  %{buildroot}/usr/share/licenses/pixez/LICENSE

%post
if [ -x /usr/bin/update-desktop-database ]; then
  /usr/bin/update-desktop-database -q /usr/share/applications 2>/dev/null || true
fi
if [ -d /usr/share/icons/hicolor ]; then
  touch --no-create /usr/share/icons/hicolor 2>/dev/null || true
  if [ -x /usr/bin/gtk-update-icon-cache ]; then
    /usr/bin/gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor 2>/dev/null || true
  fi
fi

%postun
if [ -x /usr/bin/update-desktop-database ]; then
  /usr/bin/update-desktop-database -q /usr/share/applications 2>/dev/null || true
fi
if [ -d /usr/share/icons/hicolor ]; then
  touch --no-create /usr/share/icons/hicolor 2>/dev/null || true
  if [ -x /usr/bin/gtk-update-icon-cache ]; then
    /usr/bin/gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor 2>/dev/null || true
  fi
fi

%files
%license /usr/share/licenses/pixez/LICENSE
/usr/bin/pixez
%dir %{pixez_libdir}
%{pixez_libdir}/pixez
%{pixez_libdir}/lib
%{pixez_libdir}/data
/usr/share/applications/com.perol.pixez.desktop
/usr/share/icons/hicolor/256x256/apps/pixez.png
