# Pizza Shop

Laravel-сервис пиццерии: REST API на JWT-аутентификации, PostgreSQL и nginx.
Всё окружение — Docker, управление — через Make.

**Стек:** PHP 8.4 · Laravel 13 · PostgreSQL 17 · nginx 1.30 · JWT (`tymon/jwt-auth`) · Docker Compose.

---

## Требования

- Docker + Docker Compose v2;
- GNU Make (Linux/macOS, WSL или Git Bash на Windows);
- свободные порты **8080** (nginx) и **54321** (PostgreSQL на хосте).

PHP, Composer и база на хосте не нужны — всё внутри контейнеров.

---

## Первый запуск

```bash
git clone https://github.com/finesko1/pizza-shop pizza-shop
cd pizza-shop
make dev-init
```

`make dev-init` создаёт `.env`, `src/.env` и `active.conf`, ставит зависимости,
применяет миграции, генерирует `JWT_SECRET` при необходимости и поднимает
активный слот приложения.

Приложение: **http://127.0.0.1:8080**

Повседневные команды:

```bash
make dev-up       # запустить dev-окружение
make dev-down     # остановить и удалить dev-контейнеры
make dev-logs     # логи (-f --tail=100)
make dev-build    # пересобрать dev-образы
make shell-dev    # shell с artisan: php artisan migrate, tinker и т.д.
```

Полный список целей — `make help`.

---

## Тестирование

Тесты идут в отдельном compose-проекте **`pizza-shop-test`** с собственной БД
(`pizza_shop_test`, `tmpfs`) — dev-база не затрагивается.

```bash
make test-init    # первый раз: подготовка окружения + запуск тестов
make test         # запуск всех тестов
make shell-test   # shell для быстрых перезапусков: php artisan test --filter=...
make test-clean   # удалить тестовый проект вместе с volume
```

Настройки: `docker-compose.test.yaml` и `src/phpunit.xml`.

---

## Quality

```bash
make cs             # проверить стиль (PHP CS Fixer)
make cs-fix         # исправить стиль
make stan           # статический анализ (PHPStan + Larastan)
make stan-baseline  # зафиксировать текущие ошибки в baseline
make rector         # dry-run рефакторинга
make rector-fix     # применить рефакторинг
```

Конфиги: `src/.php-cs-fixer.dist.php`, `src/phpstan.neon.dist`, `src/rector.php`.
Скрипты продублированы в `src/composer.json` (`composer cs`, `composer stan`, `composer rector`).

Перед коммитом:

```bash
make cs && make stan && make rector && make test
```

---

## CI (GitLab)

Pipeline описан в `.gitlab-ci.yml` и запускается на каждый push и merge request.
Стадии: `build` (production- и CI-образы) и `code-quality`.

Quality-jobs запускают те же проверки, что и локально:

| Job | Локальный аналог |
|---|---|
| `test` | `make test` |
| `php-cs-fixer` | `make cs` |
| `phpstan` | `make stan` |
| `rector` | `make rector` |

Для runner'а нужны Container Registry и Docker-in-Docker (privileged).
Секреты в `.env` не коммитятся: CI создаёт `src/.env` из `src/.env.example`
и генерирует `APP_KEY`.

---

## Аутентификация

JWT-аутентификация на `tymon/jwt-auth`, отдельный guard `api`
(`src/config/auth.php`). Секрет хранится в `src/.env` (`JWT_SECRET`),
время жизни — `JWT_TTL`, refresh — `JWT_REFRESH_TTL`.

```bash
make jwt-check      # проверить, что секрет задан и токены подписываются/читаются
make jwt-generate   # сгенерировать новый JWT_SECRET (спросит подтверждение)
make jwt-generate FORCE=1  # перегенерировать без подтверждения
```

После смены секрета все ранее выданные токены становятся недействительными.
`jwt-check` автоматически выполняется в `make dev-up`, `make prod-up` и `make deploy`.