"""Datos semilla oficiales para el catalogo de agencias, atractivos y tours de Ica.
Es idempotente (se puede ejecutar varias veces sin duplicar registros).
"""
import asyncio
from decimal import Decimal
from uuid import uuid4

from sqlalchemy import select
from sqlalchemy.orm import selectinload

from src.core.database import SesionAsincronaLocal, motor
from src.modules.catalog.models import Agency, Attraction, AttractionImage, Category, Tour
from src.core.security import hash_password
from src.modules.users.models import User, UserRole, AuthProvider, ROLE_DIRCETUR_ADMIN_ID
from src.shared.utils import utc_ahora

CATEGORIAS = [
    ("Sandboarding", "sandboarding"),
    ("Aventura", "aventura"),
    ("Cultural", "cultural"),
    ("Gastronomía y vino", "gastronomia"),
    ("Naturaleza", "naturaleza"),
]

# nombre, descripción, lat, lon, distrito, recomendación oficial, categorías
ATRACTIVOS = [
    (
        "Oasis de Huacachina",
        "Laguna natural rodeada de dunas, punto de partida de paseos en buggy y sandboarding.",
        -14.087265, -75.763105, "Ica",
        "Lleva protector solar, lentes y evita el mediodía en temporada de verano.",
        ["sandboarding", "aventura", "naturaleza"],
    ),
    (
        "Palmera de las 7 Cabezas (Cachiche)",
        "Lugar tradicional conocido por la enigmática Palmera de las 7 Cabezas, sus leyendas místicas y la brujería de Cachiche.",
        -14.094789, -75.735570, "Ica",
        "Visita en horas de la mañana para recorrer con menos calor.",
        ["cultural"],
    ),
    (
        "Plaza de Armas de Ica",
        "Centro histórico de la ciudad, rodeado de la catedral y edificios coloniales.",
        -14.063804, -75.728825, "Ica",
        "Visita al atardecer para disfrutar de la iluminación de la plaza y degustar las tradicionales tejas y chocotejas iqueñas en los portales.",
        ["cultural"],
    ),
    (
        "Viña Tacama",
        "La viña y bodega más antigua de Sudamérica, cuna de vinos y piscos de prestigio internacional.",
        -14.000958, -75.716955, "Ica",
        "Reserva tu recorrido con anticipación y disfruta de la cata dirigida.",
        ["gastronomia", "cultural"],
    ),
    (
        "Bodega y Viñedos Sotelo (Subtanjalla)",
        "Tradicional viñedo y bodega pisquera artesanal de Subtanjalla, cuna de vinos y piscos de alta calidad.",
        -14.002123, -75.739003, "Subtanjalla",
        "Consume alcohol con responsabilidad y reserva el transporte de regreso.",
        ["gastronomia", "cultural"],
    ),
    (
        "Bodega Tres Generaciones (Subtanjalla)",
        "Bodega tradicional pisquera artesanal con más de un siglo de tradición en la elaboración de pisco puro y acholado.",
        -14.009363, -75.754251, "Subtanjalla",
        "Ideal para recorridos enoturísticos y maridajes con postres típicos.",
        ["gastronomia", "cultural"],
    ),
    (
        "Cañón de los Perdidos",
        "Formaciones desérticas y paisajes de gran valor geológico, de acceso en 4x4.",
        -14.737226, -75.509457, "Ocucaje",
        "Ir con agencia formal: la cobertura de red es limitada. Lleva agua suficiente.",
        ["aventura", "naturaleza"],
    ),
    (
        "Islas Ballestas",
        "Conjunto de islas rocosas habitadas por lobos marinos, pingüinos de Humboldt y millones de aves guaneras.",
        -13.735943, -76.394191, "Paracas",
        "Embarque en deslizadores autorizados con chaleco salvavidas obligatorio.",
        ["naturaleza", "aventura"],
    ),
    (
        "Reserva Nacional de Paracas",
        "Área protegida costera con impresionantes paisajes desérticos y playas vírgenes.",
        -13.911640, -76.318399, "Paracas",
        "Respeta los senderos señalizados y no dejes residuos en la reserva.",
        ["naturaleza"],
    ),
    (
        "Playa Roja",
        "Singular playa de arena roja volcánica rodeada de acantilados desérticos en Paracas.",
        -13.886700, -76.287200, "Paracas",
        "Acceso exclusivamente peatonal en miradores para preservar el ecosistema.",
        ["naturaleza"],
    ),
    (
        "Playa La Mina",
        "Bahía de aguas calmas y cristalinas protegida por cerros desérticos, ideal para el baño.",
        -13.911591, -76.318357, "Paracas",
        "Lleva protector solar y sombrilla; el sol es intenso todo el año.",
        ["naturaleza"],
    ),
    (
        "Playa Hermosa de Marcona",
        "Hermosa playa y costa virgen de la ensenada de Marcona, rica en biodiversidad marina.",
        -15.358300, -75.175000, "Marcona",
        "Excelente punto para observación de fauna marina y fotografía.",
        ["naturaleza"],
    ),
]

# nombre, ruc, validada, registro, teléfono, email
DURACIONES_ATRACTIVOS: dict[str, int] = {
    "Oasis de Huacachina": 180,
    "Palmera de las 7 Cabezas (Cachiche)": 60,
    "Plaza de Armas de Ica": 45,
    "Viña Tacama": 150,
    "Bodega y Viñedos Sotelo (Subtanjalla)": 90,
    "Bodega Tres Generaciones (Subtanjalla)": 90,
    "Cañón de los Perdidos": 300,
    "Islas Ballestas": 120,
    "Reserva Nacional de Paracas": 240,
    "Playa Roja": 60,
    "Playa La Mina": 180,
    "Playa Hermosa de Marcona": 150,
}

CDN_BASE = "https://raw.githubusercontent.com/PauloMP-25/Ika-travel-platform/main/imagenes_lugares_turisticos"

FOTOS_ATRACTIVOS: dict[str, list[str]] = {
    "Oasis de Huacachina": [
        f"{CDN_BASE}/carrusel_1_huacachina.jpg",
        f"{CDN_BASE}/detalle_sandboarding_1.jpg",
        f"{CDN_BASE}/detalle_sandboarding_2.jpg",
    ],
    "Palmera de las 7 Cabezas (Cachiche)": [
        f"{CDN_BASE}/Cachiche_1.jpg",
        f"{CDN_BASE}/detalle_buggy_2.jpg",
        f"{CDN_BASE}/Cachiche_2.jpg",
    ],
    "Plaza de Armas de Ica": [
        f"{CDN_BASE}/carrusel_3_sandboarding.jpg",
        f"{CDN_BASE}/carrusel_2_vinos.jpg",
        f"{CDN_BASE}/Señor_L_1.jpg",
    ],
    "Viña Tacama": [
        f"{CDN_BASE}/act_vinos.jpg",
        f"{CDN_BASE}/detalle_vinos_2.jpg",
        f"{CDN_BASE}/detalle_vinos_3.jpg",
    ],
    "Bodega y Viñedos Sotelo (Subtanjalla)": [
        f"{CDN_BASE}/detalle_vinos_2.jpg",
        f"{CDN_BASE}/Viñedo_piscos_artesanales_1.jpg",
        f"{CDN_BASE}/act_vinos.jpg",
    ],
    "Bodega Tres Generaciones (Subtanjalla)": [
        f"{CDN_BASE}/detalle_vinos_3.jpg",
        f"{CDN_BASE}/Viñedo_piscos_artesanales_2.jpg",
        f"{CDN_BASE}/act_vinos.jpg",
    ],
    "Cañón de los Perdidos": [
        f"{CDN_BASE}/act_buggy1.jpg",
        f"{CDN_BASE}/Ca%C3%B1on_1.jpg",
        f"{CDN_BASE}/detalle_buggy_3.jpg",
    ],
    "Islas Ballestas": [
        f"{CDN_BASE}/act_ballestas1.jpg",
        f"{CDN_BASE}/detalle_ballestas_2.jpg",
        f"{CDN_BASE}/detalle_ballestas_3.jpg",
    ],
    "Reserva Nacional de Paracas": [
        f"{CDN_BASE}/act_reserva1.jpg",
        f"{CDN_BASE}/detalle_reserva_2.jpg",
        f"{CDN_BASE}/detalle_reserva_3.jpg",
    ],
    "Playa Roja": [
        f"{CDN_BASE}/detalle_reserva_2.jpg",
        f"{CDN_BASE}/act_reserva1.jpg",
        f"{CDN_BASE}/detalle_reserva_3.jpg",
    ],
    "Playa La Mina": [
        f"{CDN_BASE}/detalle_reserva_3.jpg",
        f"{CDN_BASE}/act_reserva1.jpg",
        f"{CDN_BASE}/detalle_reserva_2.jpg",
    ],
    "Playa Hermosa de Marcona": [
        f"{CDN_BASE}/act_reserva1.jpg",
        f"{CDN_BASE}/detalle_reserva_2.jpg",
        f"{CDN_BASE}/detalle_reserva_3.jpg",
    ],
}

AGENCIAS = [
    ("Huacachina Tours S.A.C.", "20279428570", True, "DIR-ICA-0104", "+51 942 401 695", "reservas@huacachinatours.com", "Av. La Angostura 355, Res. La Angostura, Ica", "Lunes a Domingo: 08:00 - 18:30", -14.049680, -75.754250),
    ("Paracas Explorer S.A.C.", "20494796202", True, "DIR-ICA-0188", "+51 926 899 756", "reservas@paracasexplorer.com", "AA.HH. Alan García Pérez Mz. D Lt. 09, El Chaco, Paracas", "Lunes a Domingo: 06:30 - 17:30", -13.834270, -76.249250),
    ("Paracas Overland S.A.C.", "20452616549", True, "DIR-ICA-0215", "+51 940 222 256", "info@paracasoverland.com.pe", "AA.HH. Alberto Tataje Muñoz Mz. B Lt. 7, El Chaco, Paracas", "Lunes a Domingo: 07:00 - 18:00", -13.832336, -76.247150),
    ("Candelabro Travel S.A.C.", "20452606233", True, "DIR-ICA-0290", "+51 56 257557", "informes@candelabrotravel.pe", "Av. La Angostura 355, Mza. A Lt. 47, Res. La Angostura, Ica", "Lunes a Domingo: 08:00 - 18:00", -14.049418, -75.753946),
    ("Ballestas Expeditions Travel Agency S.R.L.", "20494587115", True, "DIR-ICA-0312", "+51 956 792 436", "reservas@ballestasexpeditions.pe", "Av. Alberto Tataje C-1, Malecón El Chaco, Paracas, Pisco, Ica", "Lunes a Domingo: 07:00 - 17:00", -13.831199, -76.246675),
    ("Ica Aventura Tours Express E.I.R.L.", "20609998811", False, None, "+51 956 001 122", "informes@icaaventuraexpress.pe", "Av. Arenales 350, Ica", "Lunes a Domingo: 09:00 - 16:00", -14.067800, -75.728600),
]

# agencia_ruc, atractivo_nombre, nombre_tour, descripción, precio, horas
TOURS = [
    # Huacachina Tours S.A.C.
    ("20279428570", "Oasis de Huacachina", "Full Day Dunas, Buggy y Sandboarding VIP",
     "Recorrido de 2 horas en arenero certificado por DIRCETUR, tablas profesionales de sandboarding, parada fotográfica al atardecer y seguro de pasajeros.", "65.00", 3),
    ("20279428570", "Cañón de los Perdidos", "Expedición 4x4 Cañón de los Perdidos + Ocucaje",
     "Traslado en camioneta 4x4 desde Ica, guía oficial de turismo, caminata por los 4 niveles del cañón, fósiles marinos y box lunch.", "180.00", 8),

    # Paracas Explorer S.A.C.
    ("20494796202", "Islas Ballestas", "Tour Marítimo Islas Ballestas y El Candelabro",
     "Navegación en deslizador oficial desde el muelle El Chaco con chaleco salvavidas, guía bilingüe y avistamiento de lobos marinos y pingüinos de Humboldt.", "55.00", 2),
    ("20494796202", "Reserva Nacional de Paracas", "Circuito Terrestre Reserva de Paracas + Playa Roja",
     "Recorrido guiado por mirador La Catedral, Playa Roja, istmo de la península y tiempo libre en Playa Lagunillas.", "50.00", 4),

    # Paracas Overland S.A.C.
    ("20452616549", "Playa La Mina", "Paracas Total: El Chaco, Playa La Mina y Miradores",
     "Transporte turístico con aire acondicionado, paradas panorámicas en acantilados y tarde de descanso en Playa La Mina.", "70.00", 5),
    ("20452616549", "Playa Roja", "Safari Fotográfico Reserva Nacional y Playa Roja",
     "Salida matutina especializada para fotografía de fauna marina, acantilados volcánicos rojos y aves migratorias.", "60.00", 3),

    # Candelabro Travel S.A.C.
    ("20452606233", "Viña Tacama", "Ruta del Pisco y Vinos: Tacama + Bodega Artesanal",
     "Visita guiada a los viñedos de Tacama, explicación del proceso de destilación, degustación de 5 variedades de pisco y vino, y traslados.", "85.00", 4),
    ("20452606233", "Palmera de las 7 Cabezas (Cachiche)", "City Tour Ica Mística: Cachiche, Luren y Plaza de Armas",
     "Recorrido cultural por el parque temático de las brujas de Cachiche, Palmera de 7 Cabezas, Santuario de Luren y chocolatería tradicional.", "45.00", 3),

    # Ballestas Expeditions Travel Agency S.R.L.
    ("20494587115", "Islas Ballestas", "Expedición Ballestas + Reserva de Paracas (Combo)",
     "Paquete combinado mañana y tarde: deslizador a Islas Ballestas + circuito terrestre completo por la Reserva Nacional de Paracas.", "95.00", 6),
    ("20494587115", "Playa Hermosa de Marcona", "Aventura Costera Marcona y Reserva San Fernando",
     "Excursión de día completo en unidad privada hacia las bahías vírgenes de Marcona con avistamiento de cóndores y lobos marinos.", "145.00", 7),

    # Operador no validado (para demostrar filtro RN-01 en pruebas de fiscalización)
    ("20609998811", "Oasis de Huacachina", "Paseo Informal en Dunas (Sin Seguro ni Registro)",
     "Servicio ofrecido por operador sin autorización formal de DIRCETUR (demostración de filtro RN-01).", "25.00", 1),
]


async def ejecutar() -> None:
    async with SesionAsincronaLocal() as db:
        categorias: dict[str, Category] = {}
        for nombre, slug in CATEGORIAS:
            cat = (await db.execute(select(Category).where(Category.slug == slug))).scalar_one_or_none()
            if cat is None:
                cat = Category(name=nombre, slug=slug)
                db.add(cat)
            categorias[slug] = cat
        await db.flush()

        atractivos: dict[str, Attraction] = {}
        for nombre, desc, lat, lon, distrito, reco, slugs in ATRACTIVOS:
            atr = (
                await db.execute(
                    select(Attraction)
                    .options(selectinload(Attraction.images))
                    .where(Attraction.name == nombre)
                )
            ).scalar_one_or_none()
            urls_reales = FOTOS_ATRACTIVOS.get(
                nombre,
                [f"{CDN_BASE}/carrusel_1_huacachina.jpg", f"{CDN_BASE}/act_reserva1.jpg"]
            )
            duracion = DURACIONES_ATRACTIVOS.get(nombre, 90)
            if atr is None:
                atr = Attraction(
                    name=nombre, description=desc, latitude=lat, longitude=lon,
                    district=distrito, official_recommendation=reco,
                    visit_duration_minutes=duracion,
                    categories=[categorias[s] for s in slugs],
                    images=[
                        AttractionImage(url=url_foto, display_order=n)
                        for n, url_foto in enumerate(urls_reales)
                    ],
                )
                db.add(atr)
            else:
                atr.visit_duration_minutes = duracion
                # Actualizar imágenes si tenían placehold.co o estaban vacías
                if any("placehold.co" in img.url for img in atr.images) or not atr.images:
                    atr.images.clear()
                    for n, url_foto in enumerate(urls_reales):
                        atr.images.append(AttractionImage(url=url_foto, display_order=n))
            atractivos[nombre] = atr
        await db.flush()

        agencias: dict[str, Agency] = {}
        for item in AGENCIAS:
            nombre, ruc, validada, registro, tel, email = item[:6]
            dir_agencia = item[6] if len(item) > 6 else "Ica, Perú"
            horario = item[7] if len(item) > 7 else "Lunes a Domingo: 08:00 - 18:00"
            lat_ag = item[8] if len(item) > 8 else None
            lon_ag = item[9] if len(item) > 9 else None
            ag = (await db.execute(select(Agency).where(Agency.ruc == ruc))).scalar_one_or_none()
            if ag is None:
                ag = Agency(
                    name=nombre, ruc=ruc, is_validated=validada,
                    dircetur_registry_number=registro,
                    validated_at=utc_ahora() if validada else None,
                    contact_phone=tel, contact_email=email,
                    address=dir_agencia, business_hours=horario,
                    latitude=lat_ag, longitude=lon_ag,
                )
                db.add(ag)
            else:
                ag.contact_phone = tel
                ag.contact_email = email
                ag.address = dir_agencia
                ag.business_hours = horario
                ag.dircetur_registry_number = registro
                if lat_ag is not None:
                    ag.latitude = lat_ag
                if lon_ag is not None:
                    ag.longitude = lon_ag
            agencias[ruc] = ag
        await db.flush()

        # Eliminar agencia ficticia 'Ika Travel and Experience' si existiera de versiones previas
        from sqlalchemy import delete, text
        await db.execute(delete(Agency).where(Agency.ruc == "20608912345"))

        for ruc, atr_nombre, nombre, desc, precio, horas in TOURS:
            if atr_nombre in atractivos and ruc in agencias:
                existe = (
                    await db.execute(
                        select(Tour).where(
                            Tour.agency_id == agencias[ruc].id, Tour.name == nombre
                        )
                    )
                ).scalar_one_or_none()
                if existe is None:
                    db.add(Tour(
                        agency_id=agencias[ruc].id, attraction_id=atractivos[atr_nombre].id,
                        name=nombre, description=desc, price=Decimal(precio), duration_hours=horas,
                    ))
        # 4. Asegurar usuario Administrador DIRCETUR Ica (Punto 7)
        admin_email = "admin@dircetur.gob.pe"
        admin_user = (await db.execute(select(User).where(User.email == admin_email))).scalar_one_or_none()
        if admin_user is None:
            admin_user = User(
                email=admin_email,
                full_name="Administrador DIRCETUR Ica",
                password_hash=hash_password("AdminDircetur2026!"),
                role=UserRole.DIRCETUR_ADMIN,
                role_id=ROLE_DIRCETUR_ADMIN_ID,
                auth_provider=AuthProvider.EMAIL,
                is_active=True,
                is_verified=True,
            )
            db.add(admin_user)
            print(f"+ Usuario Administrador DIRCETUR creado: {admin_email} (Clave: AdminDircetur2026!)")
        else:
            admin_user.role = UserRole.DIRCETUR_ADMIN
            admin_user.role_id = ROLE_DIRCETUR_ADMIN_ID
            admin_user.is_active = True
            admin_user.is_verified = True

        # 5. Limpieza preventiva SOLO si se pasa --reset-users (seguro para producción/VPS)
        import sys
        if "--reset-users" in sys.argv:
            await db.execute(text("DELETE FROM favorites;"))
            await db.execute(text("DELETE FROM sos_reports;"))
            await db.execute(text("DELETE FROM tourist_incident_reports;"))
            await db.execute(text("DELETE FROM password_reset_tokens;"))
            await db.execute(text("DELETE FROM usage_events;"))
            await db.execute(text("DELETE FROM users WHERE email != 'admin@dircetur.gob.pe';"))

        await db.commit()
    await motor.dispose()
    print("Catalogo oficial, tours, usuario DIRCETUR y resenas sincronizados exitosamente.")


if __name__ == "__main__":
    asyncio.run(ejecutar())
