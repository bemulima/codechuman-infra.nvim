.PHONY: test
test: test-portable
	NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/headless.lua
	NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/providers.lua
	NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/explorer.lua
	NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/terminals.lua
	NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/browser.lua
	NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/clients.lua

.PHONY: test-dadbod
test-dadbod:
	NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/dadbod.lua
	NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/accept_fixture.lua

.PHONY: test-portable
test-portable:
	@NVIM="$$(command -v nvim)" && PATH=/nonexistent NVIM_LOG_FILE=/dev/null "$$NVIM" --headless -u NONE -i NONE -l tests/portable.lua

.PHONY: bench
bench:
	@sh tests/bench.sh
