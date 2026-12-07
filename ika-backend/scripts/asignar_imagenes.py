# -*- coding: utf-8 -*-
"""Asigna a cada atractivo sus fotos reales, alojadas en Cloudinary.

Por que existe este script y no basta con el seed: el seed solo repone
imagenes cuando la ficha no tiene ninguna o cuando apuntan a placehold.co.
Aqui hay que **sustituir** fotos que si existen pero son de otro sitio (la
Plaza de Armas mostraba sandboarding y una foto del Senor de Luren; Playa Roja,
La Mina y Marcona compartian las mismas fotos de la Reserva).

Y por que Cloudinary y no raw.githubusercontent.com, que es lo que habia:
GitHub limita las peticiones por volumen y no tiene cache de borde. Al
comprobar 36 imagenes seguidas empezo a rechazarlas, asi que con varios
turistas a la vez las fotos dejarian de cargar.

Es idempotente: se puede ejecutar las veces que haga falta.

    python -m scripts.asignar_imagenes            # aplica los cambios
    python -m scripts.asignar_imagenes --simular  # solo dice que haria
"""
import asyncio
import sys

from sqlalchemy import select
from sqlalchemy.orm import selectinload

from src.core.database import SesionAsincronaLocal, motor
from src.modules.catalog.models import Attraction, AttractionImage

# Nombre exacto del atractivo en la base de datos -> sus fotos, en orden.
# La primera es la portada.
FOTOS: dict[str, list[str]] = {
    "Plaza de Armas de Ica": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647655/ika-travel/plaza-de-armas-de-ica/01-captura-de-pantalla-2025-12-13-110534.png",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647656/ika-travel/plaza-de-armas-de-ica/02-obeliscos-representando-culturas-nazca-y-paracas.webp",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647657/ika-travel/plaza-de-armas-de-ica/03-images-1.jpg",
    ],
    "Playa Roja": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647658/ika-travel/playa-roja/01-caption.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647659/ika-travel/playa-roja/02-images.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647660/ika-travel/playa-roja/03-images-3.jpg",
    ],
    "Playa La Mina": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647661/ika-travel/playa-la-mina/01-playa-mina.webp",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647662/ika-travel/playa-la-mina/02-me-encanto-tanto-este.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647670/ika-travel/playa-la-mina/03-xs3ejwepxbd4jhhe4pasge7q5e.png",
    ],
    "Cañón de los Perdidos": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647671/ika-travel/canon-de-los-perdidos/01-ca%C3%B1on-1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647672/ika-travel/canon-de-los-perdidos/02-ca%C3%B1on-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647674/ika-travel/canon-de-los-perdidos/03-ca%C3%B1on-3.jpg",
    ],
    "Palmera de las 7 Cabezas (Cachiche)": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647675/ika-travel/palmera-de-las-7-cabezas/01-cachiche-1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647676/ika-travel/palmera-de-las-7-cabezas/02-cachiche-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647678/ika-travel/palmera-de-las-7-cabezas/03-cachiche-3.jpg",
    ],
    "Bodega y Viñedos Sotelo (Subtanjalla)": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647679/ika-travel/bodega-y-vinedos-sotelo/01-a0f96988.avif",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647680/ika-travel/bodega-y-vinedos-sotelo/02-images.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647681/ika-travel/bodega-y-vinedos-sotelo/03-images-1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647682/ika-travel/bodega-y-vinedos-sotelo/04-images-2.jpg",
    ],
    "Bodega Tres Generaciones (Subtanjalla)": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647683/ika-travel/bodega-tres-generaciones/01-vi%C3%B1edo-piscos-artesanales-1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647684/ika-travel/bodega-tres-generaciones/02-vi%C3%B1edo-piscos-artesanales-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647685/ika-travel/bodega-tres-generaciones/03-vi%C3%B1edo-piscos-artesanales-3.jpg",
    ],
    "Viña Tacama": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647686/ika-travel/vina-tacama/01-carrusel-2-vinos.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647687/ika-travel/vina-tacama/02-detalle-vinos-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647689/ika-travel/vina-tacama/03-detalle-vinos-3.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647691/ika-travel/vina-tacama/04-act-vinos.jpg",
    ],
    "Islas Ballestas": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647692/ika-travel/islas-ballestas/01-act-ballestas1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647693/ika-travel/islas-ballestas/02-detalle-ballestas-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647694/ika-travel/islas-ballestas/03-detalle-ballestas-3.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647695/ika-travel/islas-ballestas/04-candelabro-1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647696/ika-travel/islas-ballestas/05-candelabro-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647697/ika-travel/islas-ballestas/06-candelabro-3.jpg",
    ],
    "Oasis de Huacachina": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647698/ika-travel/oasis-de-huacachina/01-carrusel-1-huacachina.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647699/ika-travel/oasis-de-huacachina/02-detalle-sandboarding-1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647699/ika-travel/oasis-de-huacachina/03-detalle-sandboarding-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647700/ika-travel/oasis-de-huacachina/04-carrusel-3-sandboarding.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647701/ika-travel/oasis-de-huacachina/05-act-buggy1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647701/ika-travel/oasis-de-huacachina/06-detalle-buggy-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647703/ika-travel/oasis-de-huacachina/07-detalle-buggy-3.jpg",
    ],
    "Reserva Nacional de Paracas": [
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647704/ika-travel/reserva-nacional-de-paracas/01-act-reserva1.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647705/ika-travel/reserva-nacional-de-paracas/02-detalle-reserva-2.jpg",
        "https://res.cloudinary.com/divad3mq2/image/upload/v1796647706/ika-travel/reserva-nacional-de-paracas/03-detalle-reserva-3.jpg",
    ],
}

# "Playa Hermosa de Marcona" no aparece aqui a proposito: no hay ninguna foto
# suya. Dejarla con las fotos de la Reserva seria mentir al turista, pero
# borrarselas la dejaria en blanco, asi que se deja como esta y se avisa.
SIN_FOTOS_PROPIAS = ["Playa Hermosa de Marcona"]


async def principal(simular: bool) -> None:
    async with SesionAsincronaLocal() as db:
        cambiados = sin_encontrar = iguales = 0

        for nombre, urls in FOTOS.items():
            fila = await db.execute(
                select(Attraction)
                .where(Attraction.name == nombre)
                .options(selectinload(Attraction.images))
            )
            atr = fila.scalar_one_or_none()
            if atr is None:
                print(f"  NO EXISTE  {nombre}")
                sin_encontrar += 1
                continue

            actuales = [i.url for i in sorted(atr.images, key=lambda i: i.display_order)]
            if actuales == urls:
                iguales += 1
                continue

            print(f"  {'(simulado) ' if simular else ''}{nombre}")
            print(f"      antes: {len(actuales)} fotos")
            print(f"      ahora: {len(urls)} fotos")
            if not simular:
                atr.images.clear()
                await db.flush()
                for n, url in enumerate(urls):
                    atr.images.append(AttractionImage(url=url, display_order=n))
            cambiados += 1

        if not simular:
            await db.commit()

        print()
        print(f"  actualizados: {cambiados}")
        print(f"  ya correctos: {iguales}")
        if sin_encontrar:
            print(f"  no encontrados en la BD: {sin_encontrar}")
        for n in SIN_FOTOS_PROPIAS:
            print(f"  SIN FOTO PROPIA, sin tocar: {n}")

    await motor.dispose()


if __name__ == "__main__":
    asyncio.run(principal("--simular" in sys.argv))
