# Склеп дня

Ежедневный пошаговый рогалик. Движок на Dart воспроизводит забег по seed и списку действий. Клиент Flutter использует Flame для изометрического поля.

## Офлайн-игра

Требуются Flutter и Dart с версиями SDK из `pubspec.yaml`. Подготовьте workspace и сгенерируйте код клиента.

```sh
cd app
flutter pub get
flutter gen-l10n
dart run build_runner build
flutter run -d chrome
```

## Локальный сетевой забег

Установите [uv](https://docs.astral.sh/uv/getting-started/installation/) и выполните команды из корня репозитория. uv использует Python 3.14 и устанавливает зависимости из `backend/uv.lock`. Django хранит данные в `backend/db-game.sqlite3`. Абсолютный путь к базе можно задать через `CRYPT_DB_PATH`.

Django запускает верификатор через Dart, поэтому сначала подготовьте workspace как описано выше и убедитесь, что `dart` доступен в `PATH`.

Исходники Django находятся в `backend/src/crypt_backend`. При синхронизации uv подключает пакет из этого каталога, поэтому правки подхватываются без переустановки.

```sh
uv sync --directory backend --locked
uv run --directory backend --locked python manage.py migrate
uv run --directory backend --locked python manage.py createsuperuser
export CRYPT_AUTH_SIGNING_KEY="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
export CRYPT_AUTH_COOKIE_INSECURE=1
uv run --directory backend --locked python manage.py runserver 127.0.0.1:8000
```

Для первого запуска создайте учётную запись и используйте её имя и пароль в игре. Ключ подписи должен содержать не менее 32 байт. Для сохранения сессий при повторном запуске сервера используйте тот же ключ. Настройка `CRYPT_AUTH_COOKIE_INSECURE=1` предназначена для локального HTTP на loopback. В развёрнутой среде используются HTTPS и защищённая cookie.

Во втором терминале запустите клиент с серверным seed. Для локального запуска Web и API используйте одинаковое имя хоста `127.0.0.1`, чтобы браузер передавал cookie при обновлении сессии.

```sh
cd app
flutter run -d chrome --web-hostname=127.0.0.1 --web-port=8080 --dart-define=CRYPT_API_URL=http://127.0.0.1:8000
```

Сервер начинает новый день в полночь UTC. После смерти или выхода у костра клиент отправляет запись действий и показывает подтверждённый результат и таблицу дня. Без `CRYPT_API_URL` игра остаётся доступна офлайн. В обоих режимах на первом этаже есть один флакон, который лечит сразу при подборе.

Могилы доступны в сетевом режиме. Если запускаете `main.dart` из IDE, укажите такой же `--dart-define=CRYPT_API_URL=…` в аргументах запуска. После подтверждённой гибели опубликуйте надпись на экране итога или откройте «Могила» под подтверждённым счётом в меню. Другой игрок увидит могилу в забеге за ту же дату, когда откроет её клетку на нужном этаже.

По умолчанию Django запускает верификатор через Dart SDK. Можно собрать отдельный бинарник и указать его абсолютный путь при запуске Django.

```sh
mkdir -p verifier/build
dart compile exe verifier/bin/verify.dart -o verifier/build/verify-run
CRYPT_VERIFIER_EXECUTABLE="$PWD/verifier/build/verify-run" uv run --directory backend --locked python manage.py runserver 127.0.0.1:8000
```

Новая локальная база создаётся командами миграции и создания аккаунта выше. Прежняя тестовая база `backend/db.sqlite3` остаётся на диске. Если Django запускает проверку через `CRYPT_VERIFIER_EXECUTABLE`, пересоберите бинарник из текущих исходников.

## Сборка для развёртывания

Из корня репозитория соберите два локальных образа Linux amd64 и манифесты с тем же тегом. Нужны Flutter, Dart, Docker Buildx и kubectl.

```sh
deploy/build-images.sh release-1 https://crypt-of-the-day.duckdns.org
sh deploy/k8s/render.sh release-1 > /tmp/crypt-of-the-day-release-1.yaml
```

Сборка создаёт образы `crypt-of-the-day-api:release-1` и `crypt-of-the-day-web:release-1`. Рендеринг манифестов не обращается к кластеру. Манифесты используют namespace `crypt-of-the-day`, отдельный том SQLite и Secret `crypt-of-the-day-api` с ключами `CRYPT_DJANGO_SECRET_KEY` и `CRYPT_AUTH_SIGNING_KEY`.

Открытые параметры регистрации заданы в ConfigMap `crypt-of-the-day-registration-settings`. Для Почты Mail используется `smtp.mail.ru:465` с `CRYPT_SMTP_SSL=1`. При таком режиме STARTTLS отключается. Значение `CRYPT_POLICY_VERSION` соответствует редакции обеих страниц `/legal/privacy.html` и `/legal/consent.html`.

Создайте Secret `crypt-of-the-day-registration` в namespace игры с паролем внешнего приложения Mail в `CRYPT_SMTP_PASSWORD` и отдельным случайным `CRYPT_OTP_SIGNING_KEY` длиной от 32 байт. При обновлении действующего кластера установите ConfigMap и добавьте обе ссылки `envFrom` из `deploy/k8s/api.yaml` в шаблон игрового API. Таймер автовыкладки меняет теги образов. После изменения Secret перезапустите игровой API. Проверьте доставку тестового письма, затем установите `CRYPT_REGISTRATION_ENABLED=1` в ConfigMap и проверьте `GET /api/auth/policy` после нового перезапуска.

Перед включением `CRYPT_TRUSTED_PROXY_CIDRS` примените политику сети `crypt-of-the-day-api-from-traefik`. Она разрешает рабочему ingress Traefik подключаться к игровому API на порту 8000 и ограничивает доступ от других pod. В текущем k3s используется сеть pod `10.42.0.0/24`. При переносе укажите сеть проверенного ingress либо оставьте настройку пустой. Traefik должен добавлять адрес своего клиента в конец `X-Forwarded-For`.

Перед включением регистрации установите `deploy/vps/crypt-of-the-day-purge-registration.{service,timer}` в `/etc/systemd/system/` на VPS. После `systemctl daemon-reload` запустите службу один раз, затем включите таймер через `systemctl enable --now crypt-of-the-day-purge-registration.timer`. Служба удаляет просроченные заявки из SQLite игрового API при первом запуске и затем каждый час.

GitHub Actions запускает тесты и собирает образы. Проверка образов открывает Web, входит через API, отправляет эталонный забег и сверяет подтверждённый результат с повтором. После успешной проверки пуша в `main` workflow публикует архив образов в релизе `deploy-<SHA>`. Таймер на VPS проверяет релиз текущего коммита, сверяет контрольную сумму и обновляет два игровых Deployment. При неуспешной проверке готовности или публичного HTTP таймер возвращает предыдущие образы. Процедура меняет образы, поэтому миграции SQLite должны быть совместимы с предыдущей версией приложения для отката.

## Тесты

```sh
cd engine
dart test
```

```sh
cd verifier
dart test
```

```sh
cd app
flutter test
```

Из корня репозитория запустите тесты Django и проверки Ruff.

```sh
uv run --directory backend --locked python manage.py test crypt_backend
uv run --directory backend --locked ruff check .
uv run --directory backend --locked ruff format --check .
```
