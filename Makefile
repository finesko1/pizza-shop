# Pizza Shop — единая точка входа.
#
#   make/common.mk    — переменные, help, .PHONY, setup, build
#   make/deploy.mk    — dev/prod-окружения, blue-green deploy, shell, JWT
#   make/quality.mk   — тесты, PHP CS Fixer, PHPStan, Rector

MAKE_DIR := make

include $(MAKE_DIR)/common.mk
include $(MAKE_DIR)/deploy.mk
include $(MAKE_DIR)/quality.mk
