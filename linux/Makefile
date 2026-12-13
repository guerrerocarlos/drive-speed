VERSION := $(shell cat ../VERSION)
BUILD := ../dist/linux
PREFIX ?= /usr/local
CFLAGS ?= -O2
WARN := -std=gnu11 -Wall -Wextra
GTK := $(shell pkg-config --cflags --libs gtk+-3.0) -lm
APP := dashboard.c gauge.c benchmark.c
HEADERS := dashboard.h gauge.h benchmark.h ../VERSION Makefile
CPPFLAGS += -DVERSION='"$(VERSION)"'

.PHONY: all test install
all: $(BUILD)/drive-speed

$(BUILD):
	mkdir -p $@

$(BUILD)/drive-speed: main.c $(APP) $(HEADERS) | $(BUILD)
	$(CC) $(CPPFLAGS) $(CFLAGS) $(WARN) main.c $(APP) -o $@ $(LDFLAGS) $(GTK)

$(BUILD)/test-ui: test-ui.c $(APP) $(HEADERS) | $(BUILD)
	$(CC) $(CPPFLAGS) $(CFLAGS) $(WARN) test-ui.c $(APP) -o $@ $(LDFLAGS) $(GTK)

$(BUILD)/test-io: test.c benchmark.c benchmark.h Makefile | $(BUILD)
	$(CC) $(CFLAGS) $(WARN) test.c benchmark.c -o $@ $(LDFLAGS) $(shell pkg-config --cflags --libs gio-2.0)

test: all $(BUILD)/test-io $(BUILD)/test-ui
	$(BUILD)/test-io
	cd $(BUILD) && NO_AT_BRIDGE=1 GSETTINGS_BACKEND=memory G_DEBUG=fatal-warnings timeout 60 xvfb-run -a ./test-ui
	desktop-file-validate drive-speed.desktop

install: all
	install -Dm755 $(BUILD)/drive-speed $(DESTDIR)$(PREFIX)/bin/drive-speed
	install -Dm644 drive-speed.desktop $(DESTDIR)$(PREFIX)/share/applications/drive-speed.desktop
	install -Dm644 ../web/app/drive-speed/dial.svg $(DESTDIR)$(PREFIX)/share/icons/hicolor/scalable/apps/drive-speed.svg
