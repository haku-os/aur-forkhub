PREFIX ?= /usr
DESTDIR ?=

.PHONY: install test check

install:
	install -Dm755 bin/forkhub "$(DESTDIR)$(PREFIX)/bin/forkhub"
	install -Dm644 systemd/forkhub.service "$(DESTDIR)$(PREFIX)/lib/systemd/system/forkhub.service"
	install -Dm644 systemd/forkhub.timer "$(DESTDIR)$(PREFIX)/lib/systemd/system/forkhub.timer"
	install -dm775 "$(DESTDIR)/etc/forkhub/repos.d"
	install -m664 repos.d/*.conf "$(DESTDIR)/etc/forkhub/repos.d/"
	@if [ "$$(id -u)" -eq 0 ] && getent group wheel >/dev/null 2>&1; then \
		chgrp wheel "$(DESTDIR)/etc/forkhub/repos.d" "$(DESTDIR)/etc/forkhub/repos.d/"*.conf; \
	fi

test:
	bash tests/test-forkhub.sh
	bash tests/test-update-divergence.sh
	bash tests/test-sync-contract.sh

check:
	bash -n bin/forkhub tests/*.sh
	@if command -v shellcheck >/dev/null 2>&1; then \
		shellcheck -e SC2034 bin/forkhub tests/*.sh; \
	fi
