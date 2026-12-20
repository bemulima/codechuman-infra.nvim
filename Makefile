.PHONY: test
test:
	NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/headless.lua
	NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/providers.lua
	NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/explorer.lua
	NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/terminals.lua
	NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/browser.lua
	NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/clients.lua

.PHONY: test-dadbod
test-dadbod:
	NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/dadbod.lua
