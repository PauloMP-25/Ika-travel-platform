# Contrato técnico del backend — RF-03 v2: recuperación de contraseña por código

Documento de entrega para el integrante responsable del **frontend Flutter**.
Todo lo que sigue fue verificado directamente contra el código actual
(`src/main.py`, `src/modules/users/router.py`, `service.py`, `schemas.py`,
`exceptions.py`, `dependencies.py`, `src/core/config.py`,
`src/core/rate_limit.py`, `src/core/exceptions.py`).

- **Revisión de código:** `c7f3a9d21b64` (head de Alembic).
- **Base de validación:** `ika_travel_test` (local), en `c7f3a9d21b64 (head)`.
- **Alcance de esta entrega:** solo backend (Python/FastAPI). **Flutter no forma
  parte de esta entrega.**

---

## 1. Alcance

RF-03 v2 implementa la recuperación de contraseña mediante:

| Paso | Descripción |
|---|---|
| 1 | Solicitud de código numérico de **6 dígitos** por correo (`forgot`) |
| 2 | Verificación del código (`verify-code`) |
| 3 | Emisión de una **autorización temporal de un solo uso** |
| 4 | Restablecimiento seguro de la contraseña (`reset`) con esa autorización |

Características transversales: respuesta idéntica exista o no el correo
(no enumera usuarios), códigos y autorizaciones guardados **solo como hash**,
rate limit y cooldown en Redis, invalidación de JWT anteriores al cambiar la
contraseña.

**El frontend Flutter no forma parte de esta entrega:** no se modificó nada en
`flutter/` ni se espera ningún cambio de esa capa en este documento.

---

## 2. URL base y documentación

Obtenidas de `src/main.py` (`PREFIJO_API = "/api/v1"`) y de la configuración
por defecto de FastAPI (no se deshabilitan `docs_url` ni `openapi_url`):

| Recurso | Ruta local |
|---|---|
| Prefijo real de la API | `/api/v1` |
| Swagger UI | `http://localhost:8000/docs` |
| Esquema OpenAPI (JSON) | `http://localhost:8000/openapi.json` |
| Raíz (mensaje de bienvenida) | `http://localhost:8000/` |
| Health check | **No existe** endpoint `/health` en el backend |

> El puerto `8000` es el por defecto de Uvicorn; si se levanta con otro, cambia
> la URL. En producción la URL base la define el despliegue (HTTPS), no este
> repositorio.

---

## 3. `POST /api/v1/auth/password/forgot`

| Campo | Valor |
|---|---|
| Ruta completa | `/api/v1/auth/password/forgot` |
| Método | `POST` |
| Autenticación | **No requerida** |
| Headers | `Content-Type: application/json`, `Accept: application/json` |
| Éxito | **202 Accepted** (siempre, salvo 422/429) |

### Request

```json
{
  "email": "maria@ejemplo.com"
}
```

| Campo | Tipo | Reglas |
|---|---|---|
| `email` | `string` (`EmailStr`) | Obligatorio; formato de correo válido |

### Validaciones (422)

- Campo `email` ausente.
- `email` con formato inválido o que no sea una cadena.
- Cualquier payload que no sea JSON válido o que lleve campos de más.

Cuerpo del 422 (manejador global `_manejar_validacion`):

```json
{
  "detail": "Los datos enviados no son válidos.",
  "codigo": "validacion_fallida",
  "errores": [ ... ]
}
```

### Respuesta 202 (mensaje genérico)

```json
{
  "detail": "Si el correo está registrado, recibirás instrucciones para recuperar tu cuenta."
}
```

Este mensaje es **idéntico** en los cuatro casos:

1. Correo registrado y elegible → se genera y envía el código.
2. Correo inexistente → no se genera nada.
3. Cuenta inactiva (`is_active = false`) → no se genera nada.
4. Cuenta creada **exclusivamente con Google** (sin contraseña local) → no se
   genera código; se envía un aviso informativo para que entre con Google.

La respuesta **no revela nunca** si el correo existe.

### Normalización del correo

`normalizar_correo()`: `strip()` + `lower()` (sin espacios y en minúsculas),
antes de consultar la base. Es la misma normalización que registro y login.

### Cooldown y rate limiting

| Mecanismo | Valor por defecto | Comportamiento |
|---|---|---|
| Cooldown por correo | `PASSWORD_RESET_COOLDOWN_SEGUNDOS = 60` | Dentro de la ventana **no se emite otro código**, pero la respuesta sigue siendo el mismo **202** (silencioso, no revela nada). `SET NX EX` en Redis; si Redis no está, se omite (fail-open). |
| Rate limit por IP | `PASSWORD_RESET_MAX_POR_IP = 5` cada `PASSWORD_RESET_VENTANA_IP_SEGUNDOS = 900` s | **429** al superar. Dependencia del router. |
| Rate limit por correo | `PASSWORD_RESET_MAX_POR_CORREO = 3` cada `PASSWORD_RESET_VENTANA_CORREO_SEGUNDOS = 3600` s | **429** al superar. Clave solo en Redis (nunca en PostgreSQL). |

El rate limit corre **antes** del cooldown, de modo que los contadores siempre
suben.

### 429

```json
{
  "detail": "Demasiadas solicitudes. Intente nuevamente en 900 segundos.",
  "codigo": "LIMITE_SOLICITUDES_EXCEDIDO",
  "retry_after": 900
}
```

(`retry_after` es la ventana restante configurada, en segundos.)

### Ejemplo completo

Request:

```http
POST /api/v1/auth/password/forgot HTTP/1.1
Content-Type: application/json

{"email": "maria@ejemplo.com"}
```

Response:

```http
HTTP/1.1 202 Accepted

{"detail": "Si el correo está registrado, recibirás instrucciones para recuperar tu cuenta."}
```

---

## 4. `POST /api/v1/auth/password/verify-code`

| Campo | Valor |
|---|---|
| Ruta completa | `/api/v1/auth/password/verify-code` |
| Método | `POST` |
| Autenticación | **No requerida** |
| Headers | `Content-Type: application/json`, `Accept: application/json` |
| Éxito | **200 OK** |

### Request

```json
{
  "email": "maria@ejemplo.com",
  "code": "003821"
}
```

| Campo | Tipo | Reglas |
|---|---|---|
| `email` | `string` (`EmailStr`) | Obligatorio; formato de correo válido |
| `code` | **`string`** | Obligatorio; **exactamente 6 caracteres numéricos**: `min_length=6`, `max_length=6`, patrón `^\d{6}$` |

> **`code` es `String`, nunca `int`.** El patrón `^\d{6}$` exige 6 dígitos y
> conserva los **ceros iniciales** (`"003821"`). Enviar el código como número
> JSON (p. ej. `3821`) produce **422** por tipo/longitud.

### 422

- `code` ausente, numérico (no string), con menos o más de 6 caracteres, o
  con caracteres no numéricos.
- `email` ausente o con formato inválido.

Cuerpo: `{"detail": "Los datos enviados no son válidos.", "codigo": "validacion_fallida", "errores": [...]}`.

### 200 (éxito)

```json
{
  "authorization": "q1w2e3r4t5y6u7i8o9p0asdfghjklzxcvbnm-_QWERTY",
  "expires_in": 600
}
```

- `authorization`: token opaco (`secrets.token_urlsafe(32)`), no contiene
  datos internos del usuario. Se devuelve **una sola vez**, en esta respuesta.
- `expires_in`: segundos hasta la expiración (`PASSWORD_RESET_AUTH_TTL_MINUTES
  × 60` = **600** con la configuración por defecto).

### 400 (código funcional `CODIGO_INVALIDO`)

```json
{
  "detail": "El código es inválido, ha expirado o ya no está disponible",
  "codigo": "CODIGO_INVALIDO"
}
```

Se devuelve en **todos** los fallos, con el mismo detalle genérico:

- correo inexistente, inactiva o cuenta solo-Google;
- código incorrecto;
- código de otro usuario;
- código expirado;
- código ya usado (un solo uso);
- código invalidado por una solicitud nueva (`/forgot`);
- código agotado.

### Reglas de negocio del código

| Regla | Valor por defecto | Detalle |
|---|---|---|
| Longitud | `PASSWORD_RESET_CODE_LENGTH = 6` | Generado con `secrets.randbelow(10**6)` + zero-padding |
| TTL | `PASSWORD_RESET_CODE_TTL_MINUTES = 10` (600 s) | Expiración fijada al generar |
| Intentos fallidos | `PASSWORD_RESET_MAX_ATTEMPTS = 3` | Incremento **atómico** (compare-and-set) |
| Tercer fallo | — | El código se **invalida** de forma atómica e idempotente |
| Un solo uso | — | El acierto consume el código con CAS; ante dos peticiones simultáneas solo una gana |
| Almacenamiento | — | Solo el **HMAC-SHA256** con `PASSWORD_RESET_PEPPER`; nunca el código en claro |
| Solicitud nueva | — | `/forgot` invalida códigos y autorizaciones anteriores (un único código activo por usuario) |

La comparación del hash es en tiempo constante (`hmac.compare_digest`).

### 429

Límite `PASSWORD_RESET_VERIFY_MAX_POR_IP = 10` intentos de verificación por
IP cada `PASSWORD_RESET_VENTANA_IP_SEGUNDOS = 900` s:

```json
{
  "detail": "Demasiadas solicitudes. Intente nuevamente en 900 segundos.",
  "codigo": "LIMITE_SOLICITUDES_EXCEDIDO",
  "retry_after": 900
}
```

### Ejemplos

Correcto:

```http
POST /api/v1/auth/password/verify-code HTTP/1.1
Content-Type: application/json

{"email": "maria@ejemplo.com", "code": "003821"}
```

```http
HTTP/1.1 200 OK

{"authorization": "q1w2e3r4t5y6u7i8o9p0asdfghjklzxcvbnm-_QWERTY", "expires_in": 600}
```

Incorrecto:

```http
POST /api/v1/auth/password/verify-code HTTP/1.1
Content-Type: application/json

{"email": "maria@ejemplo.com", "code": "000000"}
```

```http
HTTP/1.1 400 Bad Request

{"detail": "El código es inválido, ha expirado o ya no está disponible", "codigo": "CODIGO_INVALIDO"}
```

Como número (inválido para el contrato):

```http
POST /api/v1/auth/password/verify-code HTTP/1.1
Content-Type: application/json

{"email": "maria@ejemplo.com", "code": 3821}
```

```http
HTTP/1.1 422

{"detail": "Los datos enviados no son válidos.", "codigo": "validacion_fallida", "errores": [ ... ]}
```

---

## 5. `POST /api/v1/auth/password/reset`

| Campo | Valor |
|---|---|
| Ruta completa | `/api/v1/auth/password/reset` |
| Método | `POST` |
| Autenticación | **No se usa el JWT**; se usa la `authorization` temporal del body |
| Headers | `Content-Type: application/json`, `Accept: application/json` |
| Éxito | **200 OK** |

### Request

```json
{
  "authorization": "q1w2e3r4t5y6u7i8o9p0asdfghjklzxcvbnm-_QWERTY",
  "new_password": "NuevaClave123"
}
```

| Campo | Tipo | Reglas (del schema `ResetPasswordRequest`) |
|---|---|---|
| `authorization` | `string` | Obligatorio; `min_length=20`, `max_length=512` |
| `new_password` | `string` | Obligatorio; `min_length=8`, `max_length=128` |

Reglas exactas de contraseña (misma política que el registro): **entre 8 y 128
caracteres**. No hay reglas adicionales de complejidad en el backend; la
longitud se valida en el schema (422) y el valor se guarda con bcrypt.

### 422

- `authorization` ausente, menor de 20 o mayor de 512 caracteres.
- `new_password` ausente, menor de 8 o mayor de 128 caracteres.

Cuerpo: `{"detail": "Los datos enviados no son válidos.", "codigo": "validacion_fallida", "errores": [...]}`.

### 200 (éxito)

```json
{"detail": "Tu contraseña ha sido restablecida correctamente."}
```

Efectos del éxito (una sola transacción):

1. `password_hash` nuevo (bcrypt).
2. `users.password_changed_at = now()` → **invalida todos los JWT emitidos
   antes** (en `get_current_user` se compara el `iat` del token con
   `password_changed_at` en segundos enteros; los anteriores reciben
   **401** `credenciales_invalidas`).
3. La autorización usada queda **consumida** (compare-and-set).
4. Se invalidan además los códigos y autorizaciones pendientes del usuario.

### 400 (código funcional `AUTORIZACION_INVALIDA`)

```json
{
  "detail": "La autorización no es válida, ha expirado o ya no está disponible.",
  "codigo": "AUTORIZACION_INVALIDA"
}
```

Se devuelve en todos los casos: autorización desconocida, expirada, ya usada,
invalidada por un `/forgot` o `/verify-code` posteriores, usuario inactiva o
cuenta solo-Google. La autorización **nunca** aparece en la respuesta.

### Reglas de la autorización

| Regla | Valor por defecto |
|---|---|
| TTL | `PASSWORD_RESET_AUTH_TTL_MINUTES = 10` (600 s) |
| Un solo uso | Sí; consumo atómico (CAS) |
| Almacenamiento | Solo el hash; en claro únicamente en la respuesta 200 de `verify-code` |
| Generación | `secrets.token_urlsafe(32)` |

### 429

Límite `PASSWORD_RESET_RESET_MAX_POR_IP = 10` cambios de contraseña por IP
cada `PASSWORD_RESET_VENTANA_IP_SEGUNDOS = 900` s, con el mismo cuerpo
`LIMITE_SOLICITUDES_EXCEDIDO` + `retry_after`.

### Ejemplos

Correcto:

```http
POST /api/v1/auth/password/reset HTTP/1.1
Content-Type: application/json

{"authorization": "q1w2e3r4t5y6u7i8o9p0asdfghjklzxcvbnm-_QWERTY", "new_password": "NuevaClave123"}
```

```http
HTTP/1.1 200 OK

{"detail": "Tu contraseña ha sido restablecida correctamente."}
```

Autorización vencida o ya usada:

```http
POST /api/v1/auth/password/reset HTTP/1.1
Content-Type: application/json

{"authorization": "authorization-vieja-que-no-es-valida-ya", "new_password": "NuevaClave123"}
```

```http
HTTP/1.1 400 Bad Request

{"detail": "La autorización no es válida, ha expirado o ya no está disponible.", "codigo": "AUTORIZACION_INVALIDA"}
```

Contraseña corta:

```http
POST /api/v1/auth/password/reset HTTP/1.1
Content-Type: application/json

{"authorization": "q1w2e3r4t5y6u7i8o9p0asdfghjklzxcvbnm-_QWERTY", "new_password": "1234567"}
```

```http
HTTP/1.1 422

{"detail": "Los datos enviados no son válidos.", "codigo": "validacion_fallida", "errores": [ ... ]}
```

---

## 6. Tabla de códigos HTTP y errores

Confirmados en `router.py`, `service.py`, `exceptions.py`, `dependencies.py`,
`rate_limit.py` y `core/exceptions.py`. **Solo los que esta implementación
puede devolver:**

| HTTP | Cuándo | Cuerpo |
|---|---|---|
| **200** | `verify-code` correcto; `reset` correcto | `{"authorization", "expires_in"}` o `{"detail": "…"}` |
| **202** | `forgot` aceptado (siempre que no sea 422/429) | `{"detail": "<mensaje genérico>"}` |
| **400** | Código o autorización inválidos | `{"detail": "…", "codigo": "CODIGO_INVALIDO"}` o `"AUTORIZACION_INVALIDA"` |
| **422** | Payload inválido (validación Pydantic) | `{"detail": "Los datos enviados no son válidos.", "codigo": "validacion_fallida", "errores": [...]}` |
| **429** | Rate limit por IP o por correo excedido | `{"detail": "Demasiadas solicitudes. Intente nuevamente en N segundos.", "codigo": "LIMITE_SOLICITUDES_EXCEDIDO", "retry_after": N}` |
| **500** | Excepción no controlada (manejador global) | `{"detail": "Error interno del servidor.", "codigo": "error_interno"}` |

**No se documenta 503:** en el flujo RF-03 no se lanza ninguna excepción 503
(`AdminNoConfiguradoException` pertenece a otra funcionalidad). Tampoco se
usan 401/403/404/409 en estos tres endpoints.

Nota de disponibilidad: los límites y el cooldown usan Redis **fail-open**:
si Redis no está disponible, se omite el límite (con advertencia en log) en
lugar de bloquear al usuario.

---

## 7. Reglas para el frontend (Flutter)

1. Tratar `code` como **String**. Nunca convertirlo a `int` ni a número en
   el JSON.
2. Respetar los **ceros iniciales** (`"003821"`, no `"3821"`).
3. **No almacenar el código** de forma permanente; solo en memoria del
   flujo (o en el campo de texto del usuario).
4. Mantener `authorization` **únicamente en memoria** (variable de estado /
   memoria volátil del proceso).
5. **No** guardar `authorization` en `SharedPreferences`, SQLite, archivos,
   `secure_storage` persistente ni en el almacenamiento del navegador.
6. **No registrar** en logs ni en analíticas: correo, código, contraseña ni
   autorización.
7. Para pedir un código nuevo, **reutilizar `POST /forgot`** (no existe
   `/resend`); recordar el cooldown de 60 s.
8. Mostrar al usuario el **mensaje genérico** del backend tal cual en
   `/forgot` (no inventar "correo no encontrado").
9. Manejar **429** como *cooldown* o *rate limit*: usar `retry_after` si
   viene, y no reintentar en bucle.
10. Considerar al **backend como autoridad** sobre expiración (10 min) y
    número de intentos (3): el frontend solo puede mostrar el estado que el
    backend devuelve; ante 400, reiniciar el flujo.
11. Enviar los códigos de estado tal cual: 202 ≠ 200 en `/forgot`.
12. Usar **HTTPS** en producción.
13. **No desactivar** la validación TLS (`badCertificate`/`onBadCertificate`
    debe quedarse en su valor por defecto).

---

## 8. Variables de entorno (solo nombres, sin valores)

### RF-03

| Variable | Obligatoria / Predeterminado |
|---|---|
| `PASSWORD_RESET_PEPPER` | **Obligatoria**: sin ella el backend **no arranca** (validado en el lifespan). Secreto: nunca se muestra ni se registra. |
| `PASSWORD_RESET_CODE_LENGTH` | Predeterminado: `6` |
| `PASSWORD_RESET_CODE_TTL_MINUTES` | Predeterminado: `10` |
| `PASSWORD_RESET_AUTH_TTL_MINUTES` | Predeterminado: `10` |
| `PASSWORD_RESET_MAX_ATTEMPTS` | Predeterminado: `3` |
| `PASSWORD_RESET_COOLDOWN_SEGUNDOS` | Predeterminado: `60` |
| `PASSWORD_RESET_MAX_POR_IP` | Predeterminado: `5` |
| `PASSWORD_RESET_VENTANA_IP_SEGUNDOS` | Predeterminado: `900` |
| `PASSWORD_RESET_MAX_POR_CORREO` | Predeterminado: `3` |
| `PASSWORD_RESET_VENTANA_CORREO_SEGUNDOS` | Predeterminado: `3600` |
| `PASSWORD_RESET_VERIFY_MAX_POR_IP` | Predeterminado: `10` |
| `PASSWORD_RESET_RESET_MAX_POR_IP` | Predeterminado: `10` |

### SMTP requeridas para enviar el código

Validadas al crear el sender (`validar_configuracion_email`); el error nombra
solo **variables**, jamás valores:

| Variable | Obligatoria / Predeterminado |
|---|---|
| `SMTP_HOST` | Predeterminado: `smtp.gmail.com` |
| `SMTP_PORT` | Predeterminado: `587` (debe estar en 1–65535) |
| `SMTP_STARTTLS` | **Debe ser `true`**; si es falsa, se reporta como falta |
| `SMTP_USER` | **Obligatoria** |
| `SMTP_PASSWORD` | **Obligatoria** (secreto: contraseña de aplicación de Gmail) |
| `SMTP_FROM` | Obligatoria **si** se quiere remitente distinto; si se omite se usa `SMTP_USER` |
| `SMTP_TIMEOUT_SEGUNDOS` | Predeterminado: `15` |

Los archivos `.env.example` y `.env.production.example` documentan estas
variables con **placeholders vacíos**; los valores reales viven solo en `.env`
(no rastreado por git).

> Un fallo de SMTP **no cambia** la respuesta HTTP: `/forgot` responde igual
> 202 y solo se loguea el tipo de error.

---

## 9. Comandos del backend (Windows PowerShell)

```powershell
# 1) Entrar al proyecto y activar el entorno virtual
cd ika-backend
.\.venv\Scripts\Activate.ps1

# 2) Instalar dependencias
pip install -r requirements.txt

# 3) Seleccionar la base de pruebas para Alembic
$env:ALEMBIC_TARGET = 'test'

# 4) Consultar la revisión actual (solo lectura)
python -m alembic current

# 5) Aplicar migraciones hasta el head  (SOLO sobre la base de pruebas)
python -m alembic upgrade head

# 6) Levantar FastAPI
uvicorn src.main:aplicacion --reload

# 7) Pruebas del módulo RF-03 (96 pruebas)
python -m pytest tests/modules/test_password_reset.py tests/modules/test_migrations.py -v

# 8) Suite completa del backend (311 passed, 1 deselected)
python -m pytest -v
```

Notas obligatorias:

- **`ALEMBIC_TARGET=test` debe usarse SOLO con la base local de pruebas
  (`ika_travel_test`).** Nunca en otros entornos: `alembic/env.py` exige
  `TEST_DATABASE_URL` y falla de forma explícita para evitar migraciones sobre
  la base equivocada. Para una base distinta, se limpia la variable
  (`Remove-Item Env:ALEMBIC_TARGET`) y se usa `URL_BASE_DATOS`.
- `pytest.ini` ya excluye por defecto las pruebas marcadas `live`
  (`addopts = -m "not live"`), por eso la suite completa reporta
  **1 deselected**.
- Para salir del entorno: `deactivate`.

---

## 10. Evidencia final de la validación

| Verificación | Resultado |
|---|---|
| Migración inicial desde esquema vacío hasta `c7f3a9d21b64` | **Correcta** |
| Downgrade a `4c8877ef9901` | **Correcto** |
| Segundo upgrade hasta `c7f3a9d21b64` | **Correcto** |
| Pruebas del módulo (RF-03) | **96 passed** |
| Suite completa del backend | **311 passed, 1 deselected, 0 failed** |
| Base utilizada | `ika_travel_test` (local); `alembic current` → `c7f3a9d21b64 (head)` |
| Base principal `ika_travel_db` | **No tocada** |
| Advertencia no bloqueante | `StarletteDeprecationWarning` relacionada con `TestClient`/`httpx` (no afecta resultados) |
| SMTP real / commit / push / Flutter | **No ejecutados** |

---

## 11. Pendientes (documentados, no ejecutados)

| # | Pendiente | Responsable |
|---|---|---|
| 1 | Integración del contrato en Flutter | Integrante de frontend |
| 2 | Prueba SMTP real (correo de código saliente) | Backend / equipo |
| 3 | Prueba integral con `paulomoronpoma@gmail.com` | Backend / equipo |
| 4 | `commit` y `push` de los cambios | Repositorio / equipo |
| 5 | Aplicación de las migraciones en otros entornos (staging/producción) | Ops |

---

## Registro de este documento

| Fecha | Detalle |
|---|---|
| 2026-11-29 | Contrato técnico creado (`docs/contrato_api_recuperacion_password.md`) a partir de la revisión directa del código en `c7f3a9d21b64`; validación Alembic de la base de pruebas confirmada en `c7f3a9d21b64 (head)` sin ejecutar migraciones. |
