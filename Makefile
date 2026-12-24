LUA := lua5.1
MODULES := lua_modules
DIST := dist
REPORTS := reports
ADDON := ziplock
# Every release raises the minor version of the last tag.
VERSION := $(shell git describe --tags --abbrev=0 --match 'v*' 2>/dev/null \
	| awk -F '[v.]' 'END { if (NR) print $$2 "." ($$3 + 1) ".0"; else print "0.1.0" }')

export LUA_PATH := $(MODULES)/share/lua/5.1/?.lua;$(MODULES)/share/lua/5.1/?/init.lua;;
export LUA_CPATH := $(MODULES)/lib/lua/5.1/?.so;;

# Extra arguments for busted, such as the format of the test report.
BUSTED_ARGS ?=

.PHONY: deps lint test integ coverage release

# Installs exactly what luarocks.lock lists.
deps:
	$(LUA) -e 'for name, version in pairs(dofile("luarocks.lock").dependencies) do print(name, version) end' \
		| sort \
		| xargs -n 2 luarocks --lua-version 5.1 --tree $(MODULES) install --deps-mode none

lint:
	$(MODULES)/bin/luacheck src spec scripts
	stylua --check src spec scripts

test:
	$(MODULES)/bin/busted $(BUSTED_ARGS) spec/unit

integ:
	$(MODULES)/bin/busted $(BUSTED_ARGS) spec/integration

# Measuring coverage uses memory itself, so the specs that measure memory are left to `integ`.
coverage:
	mkdir -p $(REPORTS)
	rm -f $(REPORTS)/coverage.*
	$(MODULES)/bin/busted --coverage --exclude-tags=memory spec/unit spec/integration
	$(MODULES)/bin/luacov
	$(LUA) scripts/coverage_badge.lua $(REPORTS)/coverage.txt $(REPORTS)/coverage.svg
	@tail -n 1 $(REPORTS)/coverage.txt

release: lint test
	rm -rf $(DIST)
	mkdir -p $(DIST)/$(ADDON)
	cp -R src/. LICENSE $(DIST)/$(ADDON)
	sed 's/@project-version@/$(VERSION)/' src/$(ADDON).toc > $(DIST)/$(ADDON)/$(ADDON).toc
	@if find $(DIST) -name '*_spec.lua' -o -name spec | grep .; then \
		echo "test files ended up in $(DIST)" >&2; \
		exit 1; \
	fi
	cd $(DIST) && zip -qr $(ADDON)-$(VERSION).zip $(ADDON)
