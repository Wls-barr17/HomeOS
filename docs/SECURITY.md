# Seguridad y privacidad

- **Cuentas locales:** PBKDF2-HMAC-SHA256 con sal aleatoria (120.000 iteraciones); comparación en tiempo constante.
- **Cuentas en la nube:** Firebase Authentication administra las credenciales; la app no guarda contraseñas.
- **Aislamiento:** todos los datos pertenecen a un hogar (`household_id`) y cada consulta local filtra por él. En Firestore, `firestore.rules` solo deja leer y escribir a los miembros del hogar, exige el sello de tiempo del servidor y prohíbe el borrado físico. Las reglas se prueban con `firebase-tests/`.
- **Sin secretos en el APK:** `google-services.json` solo contiene identificadores del cliente y está excluido de Git. No se usa ninguna cuenta de servicio ni clave de API privada.
- **Documentos:** los archivos se copian al almacenamiento privado de la app (`files/documents/`) y se abren con un `FileProvider` con permiso temporal de lectura. No se suben a la nube.
- **Límites:** la base SQLite no está cifrada aparte del cifrado del propio Android; alguien con acceso root podría leerla. En modo local no hay recuperación de contraseña. La copia de seguridad de Android está desactivada (`allowBackup=false`), así que desinstalar la app borra los datos locales que no se hayan sincronizado.
