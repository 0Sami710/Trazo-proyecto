# Trazo — cómo compilarla e instalarla desde Windows

Apple solo permite compilar apps de iPhone con Xcode, que solo existe en Mac. La solución sin Mac: **GitHub compila la app en un Mac en la nube (gratis)** y tú instalas el resultado en tu iPhone con **Sideloadly** desde Windows.

Lo que necesitas: tu laptop con Windows, un cable USB para el iPhone, y un Apple ID (el normal sirve; si prefieres, crea uno aparte solo para esto).

---

## Parte 1 — Compilar la app en la nube (una sola vez, ~15 min)

1. Crea una cuenta gratis en <https://github.com>.
2. Instala **GitHub Desktop** desde <https://desktop.github.com> e inicia sesión con tu cuenta.
3. Descomprime `Trazo-proyecto.zip` en una carpeta (por ejemplo `C:\Trazo-proyecto`). Dentro deben verse `project.yml`, la carpeta `Trazo` y la carpeta `.github`.
4. En GitHub Desktop: **File > Add local repository…** y elige esa carpeta. Si dice que no es un repositorio, pulsa **create a repository** y luego **Create repository**.
5. Escribe un mensaje cualquiera (por ejemplo "Primera versión") y pulsa **Commit to main**.
6. Pulsa **Publish repository**.
   - Si dejas marcado *Keep this code private*, el repositorio será privado. GitHub da una cuota mensual gratis para compilar en repositorios privados, pero los minutos en Mac cuentan más que en Linux. Si se agota, desmarca la casilla y publícalo como público (en repositorios públicos compilar es gratis; el código de esta app no tiene nada secreto).
7. En <https://github.com> abre tu repositorio y entra a la pestaña **Actions**. Verás una ejecución llamada **Compilar app iOS** en curso (si no, elige el flujo a la izquierda y pulsa **Run workflow**). Tarda unos 5 a 10 minutos.
8. Cuando salga la marca verde, entra a esa ejecución y baja hasta **Artifacts**. Descarga **Trazo-ipa**, descomprime el zip y tendrás el archivo **`Trazo.ipa`**.

### Si sale una X roja (error de compilación)
Es posible: esta app nunca se ha compilado en un Mac real. Abre la ejecución fallida, entra al paso **Mostrar errores de compilación**, copia las líneas que digan `error:` y pégamelas aquí. Yo corrijo el código; tú sustituyes los archivos de la carpeta `Trazo`, haces *Commit* y *Push origin* en GitHub Desktop, y GitHub vuelve a compilar solo.

---

## Parte 2 — Preparar el iPhone y la laptop (una sola vez)

1. En Windows, desinstala **iTunes** y **iCloud** si los tienes de la Microsoft Store. Instala las versiones **de la web de Apple** (no de la Microsoft Store): iTunes desde <https://www.apple.com/itunes/download/win64> e iCloud buscando "Descargar iCloud para Windows" en support.apple.com. Sideloadly no funciona con las versiones de la Microsoft Store.
2. Descarga e instala **Sideloadly** desde <https://sideloadly.io>.
3. En el iPhone: **Ajustes > Privacidad y seguridad > Modo de desarrollador**, actívalo y deja que el teléfono se reinicie.
   - Si esa opción no aparece, instala primero la app con Sideloadly (Parte 3): la opción suele aparecer después. Luego actívala, reinicia y abre la app.

---

## Parte 3 — Instalar la app en tu iPhone

1. Conecta el iPhone a la laptop por USB, desbloquéalo y toca **Confiar en este ordenador**.
2. Abre **Sideloadly**. Arriba debe aparecer tu iPhone.
3. Escribe tu **Apple ID** y arrastra `Trazo.ipa` a la ventana.
4. Pulsa **Start** y escribe la contraseña cuando la pida.
   - Si tu Apple ID tiene verificación en dos pasos, puede pedirte el código que llega a tus dispositivos. Si Sideloadly rechaza la contraseña, genera una "contraseña específica de app" desde la página de tu cuenta de Apple y úsala.
   - Esta compilación se instala como **Trazo Beta** con el identificador `com.trazo.app.beta`, separado de la app original. Deja ese Bundle ID al firmar para conservar ambas; si debes cambiarlo, usa otro identificador único que no sea el de Trazo original.
5. Cuando termine, en el iPhone ve a **Ajustes > General > VPN y gestión de dispositivos**, toca tu Apple ID y **Confiar**.
6. Abre **Trazo** y acepta los permisos de ubicación y de calendario cuando los pida.

### Límites de una cuenta Apple gratuita
- La app **deja de abrir a los 7 días**. Para renovarla, conecta el iPhone y vuelve a instalarla con Sideloadly (Sideloadly también puede refrescarla automáticamente mientras esté abierto en la laptop).
- Máximo **3 apps** instaladas de esta forma a la vez.
- Para evitar los 7 días hace falta el Apple Developer Program de pago (99 USD al año).

---

## Cómo se prueba sin Mac

No hay simulador en Windows. Se prueba directamente en tu iPhone:
1. Si algo falla o quieres cambiar algo, me dices qué ves.
2. Yo te doy los archivos corregidos.
3. Sustituyes los archivos de la carpeta `Trazo`, *Commit* y *Push* en GitHub Desktop.
4. GitHub compila de nuevo, descargas el nuevo `Trazo.ipa` y lo vuelves a instalar con Sideloadly (se instala encima; normalmente tus rutas y eventos se conservan si el Bundle ID es el mismo, pero no lo garantizo, así que no dependas de esos datos como única copia).

---

## Importar entrenamientos y carreras desde otra IA

En la pestaña **Calendario**, toca **+ > Importar JSON**, pega el JSON y revisa la vista previa. La app no genera ni sugiere entrenamientos: solo lee lo que pegues. En esa pantalla, **Formato esperado** muestra un ejemplo y un botón para copiarlo y dárselo a la otra IA.

```json
{
  "events": [
    { "title": "Rodaje suave", "type": "workout", "date": "2026-12-20", "time": "07:00", "distance_km": 8, "notes": "Ritmo cómodo" },
    { "title": "Carrera 10K", "type": "race", "date": "2027-03-14", "time": "06:00", "distance_km": 10 }
  ]
}
```

- `type`: `workout` (entrenamiento) o `race` (carrera).
- `date`: `AAAA-MM-DD`. `time`: `HH:mm` (opcional, por defecto 07:00).
- `distance_km`: distancia recomendada (entrenamiento) o total (carrera).
- `notes`: opcional.

## Correr y grabar carreras (pestaña "Correr")

1. Elige una ruta guardada o "Sin ruta (carrera libre)" y pulsa **Iniciar**. La primera vez iOS pide permiso de ubicación y de movimiento (el barómetro mide la altimetría); acepta los dos.
2. Corre con la pantalla bloqueada si quieres: la grabación sigue (verás el indicador azul de ubicación).
3. **Pausa** detiene el tiempo y la distancia; **Reanudar** continúa; **Finalizar** pide confirmar y guarda la carrera.
4. Al terminar verás el resumen con mapa, ritmo medio, desnivel, altimetría y parciales por km. Una carrera libre se puede guardar como ruta.
5. El historial está en el ícono del reloj, arriba a la derecha.

Durante una carrera también aparece una Actividad en Vivo en la pantalla bloqueada y, en iPhone compatibles, en la Isla Dinámica. Muestra ritmo actual, ritmo medio y distancia; se actualiza mientras la app recibe GPS. Si no aparece, revisa que las Actividades en Vivo estén permitidas para Trazo en los Ajustes del iPhone.

Si la app se cierra durante una carrera, al volver a la pestaña "Correr" aparece "Recuperar" o "Descartar" (el tiempo desde el último guardado, cada ~15 s, cuenta como pausa).

## Vibración y sonido

- **Carrera:** al iniciar, pausar, reanudar, finalizar y al completar cada kilómetro.
- **Rutas:** vibración ligera al añadir un punto, deshacer, borrar y guardar.
- Se pueden apagar por separado en la pestaña "Correr" (interruptores "Vibración" y "Sonido"), y ahí mismo está el botón "Probar".
- Con la app abierta se usa `UIImpactFeedbackGenerator`. Apple documenta que esa háptica solo funciona con la app en primer plano, así que con la pantalla bloqueada se usa `AudioServicesPlaySystemSound` (vibración del sistema).
- Los sonidos dependen del volumen del timbre y se silencian con el interruptor lateral. Con la pantalla bloqueada puede que no se oigan; la vibración es la señal fiable.
- Los números de sonido del sistema no están documentados por Apple. Si alguno no suena en tu iOS, se cambia por otro.

## Altimetría de las rutas

El editor muestra el desnivel (↑ ↓) y un perfil mientras trazas, y el detalle de cada ruta guardada muestra desnivel, altura máxima y perfil. Las rutas antiguas lo calculan la primera vez que las abres. La elevación del terreno viene de Open-Meteo (modelo Copernicus, ~90 m de resolución), así que es aproximada y requiere internet.

## Carreras completadas y exportación para IA

- En **Calendario**, los días con carreras grabadas muestran un punto verde; al elegir el día aparecen en "Completadas".
- **+ > Exportar para IA** genera un JSON con las carreras hechas y los eventos programados entre dos fechas, para copiarlo o compartirlo. No incluye coordenadas GPS.

## Limitaciones conocidas

- El acceso al calendario es de solo escritura: la app crea eventos en el Calendario del iPhone, pero no puede editarlos ni borrarlos. Si cambias o eliminas un evento en Trazo, ajústalo también en la app Calendario.
- La cobertura de direcciones a pie de Apple Maps varía según el país; donde no haya datos se dibuja una línea recta (se avisa en pantalla).
- El tiempo estimado de una ruta usa un ritmo fijo de 6 min/km.
