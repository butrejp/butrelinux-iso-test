# syntax=docker/dockerfile:1

# This repository builds a derived live-media image
ARG BASE_IMAGE=ghcr.io/butrelinux/live:latest
FROM ${BASE_IMAGE}

USER 0

RUN dnf -y install \
      dracut-live \
      flatpak \
      grub2-efi-x64-cdboot \
      grub2-pc-modules \
      xorriso \
      isomd5sum \
      sudo \
      && dnf clean all \
      && rm -rf /var/cache/dnf

RUN set -eux; \
    found_kernel=0; \
    for module_dir in /usr/lib/modules/*; do \
      [ -f "${module_dir}/vmlinuz" ] || continue; \
      found_kernel=1; \
      kernel_version="${module_dir##*/}"; \
      DRACUT_NO_XATTR=1 dracut \
        --force \
        --zstd \
        --reproducible \
        --no-hostonly \
        --add "dmsquash-live dmsquash-live-autooverlay" \
        "${module_dir}/initramfs.img" \
        "${kernel_version}"; \
    done; \
    test "${found_kernel}" -eq 1

RUN set -eux; \
    test -s /boot/efi/EFI/centos/grubx64.efi; \
    test -s /boot/efi/EFI/centos/gcdx64.efi; \
    test -d /usr/lib/grub/i386-pc; \
    install -d -m 0755 /boot/efi/EFI/BOOT; \
    install -m 0644 \
      /boot/efi/EFI/centos/grubx64.efi \
      /boot/efi/EFI/BOOT/BOOTX64.EFI

RUN set -eux; \
    dnf -y install livesys-scripts; \
    printf '%s\n' 'livesys_session=kde' \
      > /etc/sysconfig/livesys; \
    systemctl enable livesys.service; \
    systemctl enable livesys-late.service; \
    systemctl enable sddm.service; \
    systemctl set-default graphical.target; \
    systemctl mask bootloader-update.service

# Install the KDE bootc installer as a system Flatpak.
# Add Flathub for desktop runtimes and TunaOS for the installer.
RUN set -eux; \
    flatpak remote-add \
      --system \
      --if-not-exists \
      flathub \
      https://dl.flathub.org/repo/flathub.flatpakrepo; \
    flatpak remote-add \
      --system \
      --if-not-exists \
      tuna-os \
      https://tunaos.org/flatpak/tuna-os.flatpakrepo

# Install the KDE runtime required by the installer, then the installer.
RUN set -eux; \
    flatpak install \
      --system \
      --noninteractive \
      --assumeyes \
      flathub \
      org.kde.Platform//6.11; \
    flatpak install \
      --system \
      --noninteractive \
      --assumeyes \
      tuna-os \
      org.tunaos.InstallerKde

# Install ButreLinux's installer configuration.
COPY installer/images.json /etc/bootc-installer/images.json
COPY installer/recipe.json /etc/bootc-installer/recipe.json

# Start the installer automatically when the live Plasma session starts.
RUN set -eux; \
    install -d -m 0755 /etc/xdg/autostart; \
    printf '%s\n' \
      '[Desktop Entry]' \
      'Name=ButreLinux Installer' \
      'Comment=Install ButreLinux' \
      'Exec=flatpak run --env=BOOTC_CUSTOM_RECIPE=/run/host/etc/bootc-installer/recipe.json org.tunaos.InstallerKde' \
      'Icon=computer' \
      'Type=Application' \
      'X-GNOME-Autostart-enabled=true' \
      > /etc/xdg/autostart/butrelinux-installer.desktop

# Permit the live user to run the installer's privileged backend.
RUN set -eux; \
    install -d -m 0755 /etc/polkit-1/rules.d; \
    printf '%s\n' \
      'polkit.addRule(function(action, subject) {' \
      '    if ((action.id === "org.bootcos.Installer.install" ||' \
      '         action.id === "org.freedesktop.policykit.exec") &&' \
      '        subject.user === "liveuser" && subject.local) {' \
      '        return polkit.Result.YES;' \
      '    }' \
      '});' \
      > /etc/polkit-1/rules.d/99-live-installer.rules

COPY iso.yaml /usr/lib/bootc-image-builder/iso.yaml
