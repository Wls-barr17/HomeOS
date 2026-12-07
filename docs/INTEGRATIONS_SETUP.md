# HomeOS: conexión a Firebase y servicios externos

## Conectar tu proyecto Firebase a HomeOS

La app ya incluye Firebase Authentication (correo/contraseña), Cloud Firestore, el plugin Android de Google Services y reglas de acceso por UID. Sigue estos pasos para vincular tu proyecto:

1. Abre [Firebase Console](https://console.firebase.google.com/) e inicia sesión con tu cuenta Google. Crea un proyecto o abre el proyecto existente que quieres usar para HomeOS.
2. En el resumen del proyecto pulsa **Añadir aplicación** y elige **Android**.
3. En **Nombre del paquete Android** escribe exactamente `com.homeos.homeos`. Puedes confirmarlo en `app/build.gradle.kts`, en el campo `applicationId`. El apodo es opcional; no necesitas SHA-1 para correo y contraseña.
4. Registra la app y descarga `google-services.json`.
5. Copia ese archivo, sin renombrarlo, a esta ruta de tu computadora: `C:\Users\wilso\Downloads\HomeOS\app\google-services.json`. No lo pongas en la carpeta raíz. El archivo está excluido de Git.
6. En Firebase Console entra a **Authentication → Comenzar → Método de acceso → Correo electrónico/contraseña**, actívalo y guarda.
7. Entra a **Firestore Database → Crear base de datos**. Elige modo de producción y una ubicación apropiada para tus usuarios. La ubicación del servicio es difícil de cambiar más adelante.
8. En la pestaña **Reglas** de Firestore, reemplaza las reglas iniciales por el contenido completo del archivo `firestore.rules` de este proyecto y pulsa **Publicar**. Sin esto, las lecturas y escrituras deben quedar bloqueadas.
9. Vuelve a Android Studio, abre la raíz `HomeOS`, pulsa **Sync Project with Gradle Files** y luego ejecuta `app` con tu teléfono o emulador conectado a internet.
10. Cuando hayas copiado el archivo y publicado las reglas, dime: **“Firebase listo”**. No es necesario que pegues el contenido del archivo aquí. Yo comprobaré el nombre del proyecto/paquete, compilaré con Google Services activo y ejecutaré el flujo de registro/login y sincronización en el dispositivo.

El archivo JSON contiene identificadores de configuración del cliente Firebase, no una clave de cuenta de servicio. Aun así, mantenlo en el proyecto local: HomeOS lo ignora en Git. Nunca descargues ni compartas una clave JSON de **cuenta de servicio**; no se debe incluir en una aplicación Android.

### Qué se probará con el proyecto real

- Registro e inicio de sesión con Firebase Authentication, y restablecimiento de contraseña.
- Creación del hogar en la nube: `households/{hid}`, `members/{uid}` y `users/{uid}` en un solo lote.
- Sincronización: un cambio hecho sin conexión sube al volver la red; reinstalar la app (o entrar desde otro teléfono) recupera el hogar completo.
- Migración única de los registros v1 que estén en `users/{uid}/modules/...`.
- Reglas: un usuario no puede leer ni escribir un hogar del que no es miembro (ya probado con el emulador en `firebase-tests/`).

Las reglas también se pueden publicar con `firebase deploy --only firestore:rules` desde la raíz del proyecto (usa `firebase.json`).

Cuando no existe `google-services.json`, la app usa el modo local. **Importante:** en cuanto se configura Firebase, el acceso pasa a hacerse solo con Firebase y las cuentas locales de ese teléfono ya no pueden iniciar sesión; sus datos siguen en la base del teléfono, pero **todavía no se trasladan solos a la nube** (pendiente, ver ROADMAP). Si ya tienes datos importantes en modo local, avísame antes de copiar `google-services.json`.

## Otros servicios del master prompt

- **Gemini:** no me envíes una API key por el chat. Para producción, la clave debe vivir en backend/Cloud Functions o un proxy autenticado; una clave incrustada en APK se puede extraer. Cuando implementemos el módulo IA, acordaremos el proyecto/proveedor y el método seguro para crear el secreto.
- **Resend:** necesita un backend seguro, `RESEND_API_KEY` como secreto de servidor y un dominio remitente verificado. No se puede guardar esa clave en el cliente Android.
- **Open Food Facts:** consulta pública; HomeOS puede integrarla sin una clave secreta.
- **Frankfurter:** consulta pública de tipos de cambio; HomeOS puede integrarla sin una clave secreta.
- **ML Kit:** escaneo/procesamiento local, sin API key personal.
- **Notificaciones locales y PDF:** no requieren API keys; se implementan con APIs Android y permisos cuando lleguemos a esos módulos.

No compartas contraseñas de Google, cuentas de servicio, tokens privados ni contraseñas de firma. Si para una integración se requiere un secreto del propietario, te pediré el nombre exacto y dónde guardarlo localmente o en backend en esa fase.

## Preparación para publicar

Para producir un AAB firmado, el propietario creará un keystore de distribución. La ruta y contraseñas se guardarán en un archivo local ignorado por Git. No se necesita el keystore para ejecutar una build debug en el móvil.
