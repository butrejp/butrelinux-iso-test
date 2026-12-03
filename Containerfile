# syntax=docker/dockerfile:1

# This repository builds a derived live-media image
ARG BASE_IMAGE=ghcr.io/butrelinux/lts:latest
FROM ${BASE_IMAGE}

USER 0

RUN dnf -y install \
      dracut-live \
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


# informational
RUN set -eux; \
    echo "=== EFI package contents ==="; \
    rpm -ql grub2-efi-x64-cdboot; \
    echo "=== All installed EFI binaries ==="; \
    find /boot /usr/lib /usr/share -type f \
      \( -iname '*.efi' -o -iname 'grub*.efi' \) \
      -print 2>/dev/null || true; \
    echo "=== GRUB BIOS modules ==="; \
    find /usr/lib/grub -maxdepth 3 -type d -print 2>/dev/null || true

RUN set -eux; \
    mkdir -p /boot/efi; \
    efi_tree="$(find /usr/lib/efi -type d -name EFI -print -quit)"; \
    test -n "${efi_tree}"; \
    cp -a "${efi_tree}/." /boot/efi/; \
    test -d /usr/lib/grub/i386-pc

# Basic live-session account and graphical boot. This is a temporary
# test-session configuration, not an installed-system account.
RUN set -eux; \
    id liveuser >/dev/null 2>&1 || useradd --create-home --shell /bin/bash liveuser; \
    usermod -aG wheel liveuser; \
    install -d -m 0755 /etc/sddm.conf.d; \
    printf '%s\n' \
      '[Autologin]' \
      'User=liveuser' \
      'Session=plasma.desktop' \
      'Relogin=false' \
      > /etc/sddm.conf.d/90-live.conf; \
    install -d -m 0755 /etc/sudoers.d; \
    printf '%s\n' 'liveuser ALL=(ALL) NOPASSWD: ALL' \
      > /etc/sudoers.d/90-liveuser; \
    chmod 0440 /etc/sudoers.d/90-liveuser; \
    systemctl enable sddm.service; \
    systemctl set-default graphical.target

COPY iso.yaml /usr/lib/bootc-image-builder/iso.yaml
