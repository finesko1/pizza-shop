# Development
dev-setup: setup
	@set -e; \
	echo ">>> [dev-setup] Установка Composer-зависимостей..."; \
	$(COMPOSE_DEV) --profile tools run --rm --entrypoint composer artisan install --no-interaction --prefer-dist; \
	echo ">>> [dev-setup] Выполнение миграций Laravel..."; \
	$(COMPOSE_DEV) --profile tools run --rm artisan migrate --force; \
	echo ">>> [dev-setup] Первоначальная настройка завершена."

dev-up: setup
	@echo ">>> [dev] Проверка JWT-настроек..."
	@$(MAKE) --no-print-directory jwt-check || (echo ">>> [dev] JWT_SECRET отсутствует или некорректен. Выполните: make jwt-generate"; exit 1)
	@echo ">>> [dev] Активный контейнер: $(ACTIVE)"
	@echo ">>> [dev] 1/2 Запуск php-fpm-$(ACTIVE) и зависимостей..."
	@$(COMPOSE_DEV) --progress quiet --profile $(ACTIVE) up -d php-fpm-$(ACTIVE)
	@echo ">>> [dev] 2/2 Запуск nginx..."
	@$(COMPOSE_DEV) --progress quiet up -d nginx
	@echo ">>> [dev] Запуск завершён."
	@echo ">>> [dev] Приложение доступно: $(call app_url,$(COMPOSE_DEV))"

dev-init: dev-setup
	@if ! grep -qE '^JWT_SECRET=.+' src/.env; then \
		echo ">>> [dev-init] JWT_SECRET не задан — генерируется..."; \
		$(MAKE) --no-print-directory jwt-generate; \
	fi
	@$(MAKE) --no-print-directory dev-up
	@echo ">>> [dev-init] Готово. Приложение запущено."

dev-build:
	@echo ">>> [dev] Активный контейнер: $(ACTIVE)"
	@echo ">>> [dev] Собираются dev-образы..."
	@$(COMPOSE_DEV) --progress quiet --profile $(ACTIVE) build
	@echo ">>> [dev] Сборка завершена."

dev-down:
	@echo ">>> [dev] Останавливаются и удаляются все dev-контейнеры (включая профили)..."
	$(COMPOSE_DEV) --progress quiet --profile "*" down
	@echo ">>> [dev] Остановка завершена."

dev-logs:
	@echo ">>> [dev] Логи dev (follow, tail=100). Ctrl+C для выхода."
	$(COMPOSE_DEV) logs -f --tail=100

# Production
prod-up: check-env init-upstream
	@echo ">>> [prod] Проверка JWT-настроек..."
	@$(MAKE) --no-print-directory jwt-check JWT_COMPOSE='$(COMPOSE_PROD)' || (echo ">>> [prod] JWT_SECRET отсутствует или некорректен. Проверьте src/.env (make jwt-generate)."; exit 1)
	@echo ">>> [prod] Активный контейнер: $(ACTIVE)"
	@echo ">>> [prod] Запускается: php-fpm-$(ACTIVE) + зависимости..."
	@$(COMPOSE_PROD) --progress quiet --profile $(ACTIVE) up -d
	@echo ">>> [prod] Запуск завершён."
	@echo ">>> [prod] Приложение доступно: $(call app_url,$(COMPOSE_PROD))"

prod-build: init-upstream
	@echo ">>> [prod] Активный контейнер: $(ACTIVE)"
	@echo ">>> [prod] Собирается образ: php-fpm-$(ACTIVE)..."
	@$(COMPOSE_PROD) --progress quiet --profile $(ACTIVE) build php-fpm-$(ACTIVE)
	@echo ">>> [prod] Собирается образ nginx (со свежим public)..."
	@$(COMPOSE_PROD) --progress quiet build nginx
	@echo ">>> [prod] Образы php-fpm-$(ACTIVE) и nginx собраны."

prod-down:
	@echo ">>> [prod] Останавливаются и удаляются все prod-контейнеры (включая профили)..."
	@$(COMPOSE_PROD) --progress quiet --profile "*" down
	@echo ">>> [prod] Остановка завершена."

prod-logs:
	@echo ">>> [prod] Логи prod (follow, tail=100). Ctrl+C для выхода."
	$(COMPOSE_PROD) logs -f --tail=100

prod-create-admin:
	@echo ">>> [prod] Создание администратора..."
	@$(COMPOSE_PROD) --profile tools run --rm artisan app:create-admin

# Blue-green deploy
deploy: check-env init-upstream
	@echo ">>> [deploy] Активный контейнер: $(ACTIVE)"
	@echo ">>> [deploy] Целевой (standby) контейнер: $(STANDBY)"
	@echo ">>> [deploy] 1/8 Сборка образов: php-fpm-$(STANDBY) + nginx..."
	@$(COMPOSE_PROD) --progress quiet --profile $(STANDBY) build php-fpm-$(STANDBY)
	@$(COMPOSE_PROD) --progress quiet build nginx
	@echo ">>> [deploy] 2/8 Проверка JWT-настроек..."
	@$(MAKE) --no-print-directory jwt-check JWT_COMPOSE='$(COMPOSE_PROD)'
	@echo ">>> [deploy] 3/8 Миграции БД: artisan migrate --force..."
	@$(COMPOSE_PROD) --progress quiet --profile tools run --rm artisan migrate --force
	@echo ">>> [deploy] 4/8 Запуск php-fpm-$(STANDBY) с ожиданием healthy..."
	@$(COMPOSE_PROD) --progress quiet --profile $(STANDBY) up -d --wait php-fpm-$(STANDBY)
	@echo ">>> [deploy] 5/8 Переключение upstream на php-fpm-$(STANDBY)..."
	@echo "server php-fpm-$(STANDBY):9000;" > $(ACTIVE_FILE)
	@echo ">>> [deploy] 6/8 Запуск/проверка nginx..."
	@$(COMPOSE_PROD) --progress quiet up -d --wait nginx
	@echo ">>> [deploy] 7/8 Проверка конфига и reload nginx..."
	@$(COMPOSE_PROD) --progress quiet exec -T nginx nginx -t
	@$(COMPOSE_PROD) --progress quiet exec -T nginx nginx -s reload
	@echo ">>> [deploy] 8/8 Остановка php-fpm-$(ACTIVE)..."
	@$(COMPOSE_PROD) --progress quiet --profile $(ACTIVE) stop php-fpm-$(ACTIVE)
	@echo ">>> [deploy] Переключено на $(STANDBY). Деплой завершён."

# Artisan shell
shell-prod:
	@echo ">>> [artisan] Открывается shell в контейнере artisan (exit для выхода)..."
	$(COMPOSE_PROD) --profile tools run --rm --entrypoint sh artisan

shell-dev:
	@echo ">>> [artisan] Открывается shell в контейнере artisan (exit для выхода)..."
	$(COMPOSE_DEV) --profile tools run --rm --entrypoint sh artisan

shell-test:
	$(COMPOSE_TEST) run --rm --entrypoint sh artisan

# JWT
jwt-check:
	@if [ ! -f src/.env ]; then \
		echo ">>> [jwt-check] src/.env отсутствует. Сначала выполните: make setup"; \
		exit 1; \
	fi
	@SECRET=$$(grep -E '^JWT_SECRET=' src/.env | tail -n1 | cut -d '=' -f2- | tr -d '\r' | sed -e 's/^"//' -e 's/"$$//' -e "s/^'//" -e "s/'$$//"); \
	if [ -z "$$SECRET" ]; then \
		echo ">>> [jwt-check] JWT_SECRET не задан в src/.env. Выполните: make jwt-generate"; \
		exit 1; \
	fi; \
	echo ">>> [jwt-check] JWT_SECRET найден (длина: $${#SECRET} символов)."; \
	echo ">>> [jwt-check] Проверка токена: подпись и разбор (Laravel bootstrap)..."; \
	RESULT=$$($(JWT_COMPOSE) --progress quiet --profile tools run --rm --no-deps --entrypoint php artisan -r 'require "vendor/autoload.php"; $$app = require "bootstrap/app.php"; $$app->make(\Illuminate\Contracts\Console\Kernel::class)->bootstrap(); try { $$provider = $$app->make("tymon.jwt.provider.jwt"); $$token = $$provider->encode(["sub" => "jwt-check", "iat" => time(), "exp" => time() + 60]); $$payload = (array) $$provider->decode($$token); echo (($$payload["sub"] ?? null) === "jwt-check") ? "valid" : "invalid"; } catch (\Throwable $$e) { echo "invalid"; }' 2>/dev/null | tr -d '\r' | tail -n1); \
	if [ "$$RESULT" = "valid" ]; then \
		echo ">>> [jwt-check] Токен корректен: JWT_SECRET подписывает и проверяет токены."; \
	else \
		echo ">>> [jwt-check] ОШИБКА: не удалось подтвердить корректность JWT_SECRET (контейнеры запущены? make dev-up)."; \
		exit 1; \
	fi

jwt-generate:
	@echo ">>> [jwt] Проверка текущего JWT-секрета..."
	@if [ ! -f src/.env ]; then \
		echo ">>> [jwt] src/.env отсутствует. Сначала выполните: make setup"; \
		exit 1; \
	fi; \
	SECRET=$$(grep -E '^JWT_SECRET=' src/.env | tail -n1 | cut -d '=' -f2- | tr -d '\r' | sed -e 's/^"//' -e 's/"$$//' -e "s/^'//" -e "s/'$$//"); \
	if [ -n "$$SECRET" ]; then \
		if [ "$(FORCE)" = "1" ]; then \
			echo ">>> [jwt] FORCE=1: перегенерация существующего JWT_SECRET без подтверждения."; \
		else \
			echo ">>> [jwt] В src/.env уже задан JWT_SECRET."; \
			echo ">>> [jwt] Перегенерация сделает все ранее выданные токены недействительными."; \
			printf ">>> [jwt] Перегенерировать? [y/N]: "; \
			read -r ANSWER || ANSWER=""; \
			case "$$ANSWER" in \
				y|Y|yes|YES|Yes) echo ">>> [jwt] Подтверждено." ;; \
				*) echo ">>> [jwt] Отменено: JWT_SECRET не изменён."; exit 0 ;; \
			esac; \
		fi; \
	else \
		echo ">>> [jwt] JWT_SECRET не задан — генерируем новый без подтверждения."; \
	fi; \
	echo ">>> [jwt] Генерация JWT_SECRET..."; \
	$(COMPOSE_DEV) --progress quiet --profile tools run --rm artisan jwt:secret --force; \
	STATUS=$$?; \
	if [ $$STATUS -ne 0 ]; then \
		echo ">>> [jwt] ОШИБКА: не удалось сгенерировать JWT_SECRET."; \
		exit $$STATUS; \
	fi; \
	echo ">>> [jwt] JWT_SECRET записан в src/.env."; \
	echo ">>> [jwt] Внимание: ранее выпущенные токены станут недействительными."
