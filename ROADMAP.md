# Canlab — Roadmap

## Completado
- [x] **Base (v1):** DAW multipista en Android (grabar, importar WAV/MP3/M4A/OGG, exportar WAV), cadena de FX, Master FX y AutoPitch.
- [x] **Autenticación (v2):** Firebase Auth con Google Sign-In y modo invitado.
- [x] **Fase 1:** Escuchar pistas al grabar (*overdub*) + monitoreo de voz en vivo, borrar/renombrar/deshacer clips individuales y zoom táctil (*pinch-to-zoom*) con ondas detalladas.
- [x] **Fase 2:** Exportación en MP3 (128 / 192 / 320 kbps con codificador nativo Shine) y cambio de nombre visible a **Canlab**.
- [x] **Fase 3 (local):** Guardar, renombrar, duplicar, abrir y eliminar proyectos localmente (esquema preparado para nube y colaboración).

## Pendiente
- [ ] **Fase 3 (nube):** Sincronización y guardado de proyectos en la nube (Firebase Blaze, Firestore + Supabase Storage o Google Drive).
- [ ] **Fase 4:** Colaboración multiusuario en un mismo proyecto (invitaciones/códigos, grabación compartida y sincronización de pistas).
- [ ] **Fase 5:** Ícono personalizado del APK (y *splash screen* opcional).

## Extras opcionales
- [ ] Metrónomo / BPM.
- [ ] Recortar o dividir clips.
- [ ] Compilación `--release` optimizada.
