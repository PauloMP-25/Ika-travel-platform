# Modelo de Dominio y Capa de Datos — Backend
## Ika Travel & Experience

**Alcance actual:**
- **Usuarios & Autenticación (`users`)**: Cuentas vinculadas por FK `role_id` al catálogo de roles de negocio `roles` (`tourist`, `dircetur_admin`), idioma preferido (`es`, `en`), preferencias turísticas de Ica y autenticación JWT / OAuth.
- **Catálogo (`catalog`)**: Atractivos turísticos, agencias formales validadas por DIRCETUR (RN-01), tours y categorías.
- **Clima & IA (`weather`)**: Integración con Aggregator Pattern (Open-Meteo, OpenWeatherMap, WeatherAPI), regla RN-03 (caché Redis 6h + persistencia de snapshots en DB), recomendador IA con Google Gemini con afinidad personalizada y alertas meteorológicas.
- **Asistencia SOS & Fiscalización DIRCETUR (`emergency`)**: Botón de pánico geolocalizado (RN-04) con despacho Celery multicanal, directorio oficial de llamadas de emergencia en Ica y denuncias de informalidad turística (RF-05 / CUN06).
- **Reseñas, Fotos & Favoritos (`reviews`)**: Calificaciones 1 a 5 estrellas con `CheckConstraint`, unicidad 1 reseña por usuario por atractivo, fotos con Patrón Strategy (`LocalStorageStrategy`, `MockStorageStrategy`) y toggle de favoritos (RN-02).
- **Geolocalización (`geo`)**: Trazado de rutas y proximidad con OSRM.

---

## 1. Módulo: Auth & Usuarios (`users`)

### 1.1 Entidades (SQLAlchemy)

**`User`**
| Campo | Tipo | Notas |
|---|---|---|
| `id` | UUID (PK) | Generado automáticamente con `uuid4` |
| `email` | String(255), unique, indexed | Email principal de acceso |
| `password_hash` | String(255), nullable | Hash con bcrypt. Null si es OAuth |
| `full_name` | String(120) | Nombre completo del usuario |
| `phone` | String(32), nullable | Para notificaciones SMS de emergencia |
| `auth_provider` | Enum(`email`, `google`, `facebook`) | Proveedor de autenticación |
| `provider_id` | String(255), nullable | Identificador externo OAuth |
| `role` | Enum(`tourist`, `dircetur_admin`) | Espejo de compatibilidad (API/cliente); fuente de verdad: `role_id` |
| `role_id` | UUID, FK → `roles.id`, NOT NULL | Llave foránea al catálogo de roles de negocio (Corrección N.º 14). Default: rol `tourist` |
| `preferred_language` | String(5), default `"es"` | `"es"` o `"en"` para internacionalización |
| `preferences` | JSON, default `[]` | Lista de categorías de interés en Ica |
| `is_active` | Boolean, default `True` | Estado de la cuenta |
| `created_at` / `updated_at` | DateTime (tz) | Auditoría temporal |

**`Role`** (tabla `roles`, Corrección N.º 14)
| Campo | Tipo | Notas |
|---|---|---|
| `id` | UUID (PK) | Fijo en el seed (`1111…0001` tourist, `2222…0002` dircetur_admin) |
| `name` | String(50), unique (`uq_roles_name`) | Actor de negocio (`tourist`, `dircetur_admin`) |
| `description` | String(255) | Descripción del rol según el informe |
| `created_at` | DateTime (tz) | Auditoría temporal |

Seed de `roles` (migración `b7c9e1f4a2d6`): `tourist` y `dircetur_admin`, alineados con los actores de negocio del informe. Los permisos de administrador (`require_dircetur_admin`, borrado de reseñas) se resuelven comparando `users.role_id` con el UUID del rol `dircetur_admin`. No se aplica RLS: el proyecto autoriza en la capa de backend (JWT + dependencias).

**`PasswordResetToken`** (RF-03 v2 — recuperación por código, migraciones `e5c1a7b93f28` + `c7f3a9d21b64`)
| Campo | Tipo | Notas |
|---|---|---|
| `id` | UUID (PK) | |
| `user_id` | UUID, FK → `users.id`, NOT NULL | `ON DELETE CASCADE`; índice `ix_password_reset_tokens_user_id` |
| `token_hash` | String(64), NOT NULL, unique (`uq_password_reset_tokens_token_hash`) | HMAC-SHA256 del **código de 6 dígitos** con pepper de entorno (nunca el código en claro) |
| `attempts` | Integer, NOT NULL, default 0 | Intentos fallidos; máximo 3 |
| `created_at` / `expires_at` | DateTime (tz) | TTL de 10 minutos |
| `used_at` | DateTime (tz), nullable | Un solo uso; también marca el bloqueo al agotar intentos y la invalidación por solicitud nueva |

**`PasswordResetAuthorization`** (RF-03 v2 — tabla nueva, migración `c7f3a9d21b64`)
| Campo | Tipo | Notas |
|---|---|---|
| `id` | UUID (PK) | |
| `user_id` | UUID, FK → `users.id`, NOT NULL | `ON DELETE CASCADE`; índice `ix_password_reset_authorizations_user_id` |
| `code_id` | UUID, FK → `password_reset_tokens.id`, nullable | `ON DELETE SET NULL` (borrar el código no borra la auth) |
| `token_hash` | String(64), NOT NULL, unique (`uq_password_reset_authorizations_token_hash`) | HMAC-SHA256 de la autorización opaca (`secrets.token_urlsafe(32)`) |
| `created_at` / `expires_at` | DateTime (tz) | TTL de 10 minutos |
| `used_at` | DateTime (tz), nullable | Consumo atómico (compare-and-set); invalidada tras cambiar la contraseña |

Head actual de Alembic: **`c7f3a9d21b64`** (`password_reset_tokens.attempts` + tabla `password_reset_authorizations` del flujo por código).

**Relaciones:**
- `Role` 1:N `User`
- `User` 1:N `Review`
- `User` 1:N `Favorite`
- `User` 1:N `SOSReport`
- `User` 1:N `TouristIncidentReport`

---

## 2. Módulo: Catálogo y Servicios Formalizados (`catalog`)

### 2.1 Entidades (SQLAlchemy)

**`Attraction`**
- `id` (UUID PK), `name` (String), `description` (Text), `latitude` (Float), `longitude` (Float), `district` (String), `official_recommendation` (Text), `is_active` (Boolean).
- Relaciones: 1:N `AttractionImage`, N:M `Category`, 1:N `Tour`, 1:N `Review`, 1:N `Favorite`.

**`Agency`**
- `id` (UUID PK), `name` (String), `ruc` (String 11, Unique), `dircetur_registry_number` (String, Nullable), `is_validated` (Boolean, RN-01), `validated_at` (DateTime), `contact_phone`, `contact_email`.
- Relaciones: 1:N `Tour`.

**`Tour`**
- `id` (UUID PK), `agency_id` (FK `agency.id`), `attraction_id` (FK `attraction.id`, Nullable), `name`, `description`, `price` (Numeric 10,2), `duration_hours` (Integer).

---

## 3. Módulo: Clima y Recomendaciones IA (`weather`)

### 3.1 Entidades (SQLAlchemy)

**`WeatherSnapshot`**
- `id` (UUID PK), `attraction_id` (FK `attraction.id`), `temperature_c` (Float), `humidity` (Integer), `wind_speed_kmh` (Float), `uv_index` (Float), `condition_code` (String), `condition_text` (String), `source_provider` (String), `captured_at` (DateTime tz).

**`WeatherAlert`**
- `id` (UUID PK), `attraction_id` (FK `attraction.id`), `alert_type` (Enum: `paracas_wind`, `extreme_uv`, `high_temperature`, `rain_hazard`), `severity` (Enum: `advisory`, `warning`, `danger`), `title`, `message`, `is_active`, `starts_at`, `expires_at`.

---

## 4. Módulo: Emergencia y Fiscalización (`emergency`)

### 4.1 Entidades (SQLAlchemy)

**`SOSReport`**
- `id` (UUID PK), `user_id` (FK `users.id`), `latitude` (Float, RN-04), `longitude` (Float, RN-04), `description` (Text), `status` (Enum: `pending`, `dispatched`, `resolved`), `created_at`, `resolved_at`.
- Relaciones: 1:N `EmergencyNotification`.

**`EmergencyNotification`**
- `id` (UUID PK), `sos_report_id` (FK `sos_reports.id`), `channel` (Enum: `push`, `email`, `sms`), `recipient` (String), `status` (Enum: `queued`, `sent`, `failed`), `sent_at`.

**`TouristIncidentReport`** (RF-05 / CUN06)
- `id` (UUID PK), `user_id` (FK `users.id`), `incident_type` (Enum: `informal_service`, `information_error`, `route_obstruction`, `safety_hazard`, `other`), `title`, `description`, `latitude` (Float, Nullable), `longitude` (Float, Nullable), `agency_name` (String, Nullable), `status` (Enum: `received`, `in_review`, `resolved`, `dismissed`), `admin_notes` (Text, Nullable), `created_at`, `updated_at`.

---

## 5. Módulo: Reseñas, Fotos y Favoritos (`reviews`)

### 5.1 Entidades (SQLAlchemy)

**`Review`**
- `id` (UUID PK), `user_id` (FK `users.id`), `attraction_id` (FK `attraction.id`), `rating` (Integer, CheckConstraint `1 <= rating <= 5`), `comment` (Text, Nullable), `created_at`, `updated_at`.
- Constraints: `UniqueConstraint("user_id", "attraction_id", name="uq_user_attraction_review")`.
- Relaciones: 1:N `ReviewImage`.

**`ReviewImage`**
- `id` (UUID PK), `review_id` (FK `reviews.id`), `image_url` (String 500), `storage_provider` (String, ej. `local`, `mock`, `s3`), `created_at`.

**`Favorite`**
- `id` (UUID PK), `user_id` (FK `users.id`), `attraction_id` (FK `attraction.id`), `created_at`.
- Constraints: `UniqueConstraint("user_id", "attraction_id", name="uq_user_attraction_favorite")`.

---

## 6. Módulo: Geolocalización (`geo`)

- Operaciones geoespaciales basadas en distancia Haversine y trazado de rutas con el servicio OSRM (`/route/v1/driving/`).
