#!/usr/bin/env bash
# ══════════════════════════════════════════════════════════════════════════════
#  backup_sd.sh — Backup completo de /home/ariel hacia microSD
#
#  Uso:
#    bash backup_sd.sh              → interactivo (pregunta dónde está la SD)
#    bash backup_sd.sh /ruta/sd     → sin preguntas, ruta directa
#    bash backup_sd.sh --dry-run    → simulación, no copia nada
# ══════════════════════════════════════════════════════════════════════════════

set -euo pipefail

# ── Colores ───────────────────────────────────────────────────────────────────
RED='\033[0;31m';  GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BLUE='\033[0;34m'; BOLD='\033[1m'; DIM='\033[2m'; RESET='\033[0m'

ok()    { echo -e "${GREEN}  ✔${RESET}  $*"; }
info()  { echo -e "${CYAN}  ℹ${RESET}  $*"; }
warn()  { echo -e "${YELLOW}  ⚠${RESET}  $*"; }
err()   { echo -e "${RED}  ✘${RESET}  $*" >&2; }
die()   { err "$*"; exit 1; }
hr()    { echo -e "${DIM}  ────────────────────────────────────────────────────${RESET}"; }
title() { echo -e "\n${BOLD}${CYAN}  $*${RESET}\n"; }

ORIGEN="/home/ariel"
DRY_RUN=false
SD_PATH_ARG=""

# ── Argumentos ────────────────────────────────────────────────────────────────
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=true ;;
    --help|-h)
      echo "Uso: bash backup_sd.sh [ruta_sd | --dry-run | --help]"
      echo ""
      echo "  ruta_sd     Ruta donde está montada la microSD (ej: /media/ariel/External)"
      echo "  --dry-run   Simula el backup sin copiar nada"
      exit 0
      ;;
    -*)  die "Opción desconocida: $arg. Usá --help." ;;
    *)   SD_PATH_ARG="$arg" ;;
  esac
done

# ══════════════════════════════════════════════════════════════════════════════
#  CABECERA
# ══════════════════════════════════════════════════════════════════════════════
clear
echo ""
echo -e "${BOLD}${BLUE}  ╔══════════════════════════════════════════════════╗${RESET}"
echo -e "${BOLD}${BLUE}  ║   💾  Backup /home/ariel → microSD              ║${RESET}"
echo -e "${BOLD}${BLUE}  ╚══════════════════════════════════════════════════╝${RESET}"
echo ""
[ "$DRY_RUN" = true ] && warn "Modo --dry-run activado. No se copiará ningún archivo."

TIMESTAMP=$(date '+%Y-%m-%d_%H-%M')
info "Fecha y hora del backup: ${BOLD}${TIMESTAMP}${RESET}"

# ══════════════════════════════════════════════════════════════════════════════
#  PASO 1 — DETECTAR Y PREGUNTAR LA RUTA DE LA SD
# ══════════════════════════════════════════════════════════════════════════════
title "📍 Paso 1 · Ubicación de la microSD"

# Detectar automáticamente dispositivos removibles montados (SD, USB)
echo -e "  ${DIM}Dispositivos detectados:${RESET}"
echo ""

CANDIDATOS=()
while IFS= read -r line; do
  MOUNT=$(echo "$line" | awk '{print $NF}')
  DEV=$(echo "$line"   | awk '{print $1}')
  SIZE=$(echo "$line"  | awk '{print $2}')
  AVAIL=$(echo "$line" | awk '{print $4}')

  # Solo dispositivos en /media o /mnt (removibles)
  if echo "$MOUNT" | grep -qE "^/media|^/mnt"; then
    CANDIDATOS+=("$MOUNT")
    LABEL=$(lsblk -no LABEL "$DEV" 2>/dev/null || echo "sin etiqueta")
    FSTYPE=$(lsblk -no FSTYPE "$DEV" 2>/dev/null || echo "")
    echo -e "    ${GREEN}→${RESET} ${BOLD}$MOUNT${RESET}"
    echo -e "       Dispositivo: ${CYAN}$DEV${RESET}  │  Tamaño: ${CYAN}$SIZE${RESET}  │  Disponible: ${CYAN}$AVAIL${RESET}  │  ${CYAN}$FSTYPE${RESET}  │  Etiqueta: ${CYAN}${LABEL}${RESET}"
    echo ""
  fi
done < <(df -h --output=source,size,used,avail,target 2>/dev/null | tail -n +2)

if [ ${#CANDIDATOS[@]} -eq 0 ]; then
  warn "No se detectaron dispositivos en /media o /mnt."
  warn "Asegurate de que la microSD esté insertada y montada antes de continuar."
  echo ""
fi

# ── Preguntar la ruta ─────────────────────────────────────────────────────────
if [ -n "$SD_PATH_ARG" ]; then
  SD_MOUNT="$SD_PATH_ARG"
  info "Ruta recibida por argumento: ${BOLD}$SD_MOUNT${RESET}"
else
  # Sugerir el primer candidato detectado
  SUGERENCIA=""
  [ ${#CANDIDATOS[@]} -gt 0 ] && SUGERENCIA="${CANDIDATOS[0]}"

  if [ -n "$SUGERENCIA" ]; then
    echo -e "  ${YELLOW}?${RESET}  ¿Dónde está montada la microSD?"
    echo -e "     ${DIM}(Enter para aceptar la sugerencia)${RESET}"
    echo -ne "     Ruta [${BOLD}${SUGERENCIA}${RESET}]: "
    read -r INPUT_PATH
    SD_MOUNT="${INPUT_PATH:-$SUGERENCIA}"
  else
    echo -ne "  ${YELLOW}?${RESET}  Ingresá la ruta donde está montada la microSD: "
    read -r SD_MOUNT
  fi
fi

# Eliminar barra final si existe
SD_MOUNT="${SD_MOUNT%/}"

# Validar que la ruta existe y es un directorio
[ -z "$SD_MOUNT" ]       && die "No ingresaste ninguna ruta."
[ ! -d "$SD_MOUNT" ]     && die "La ruta '${SD_MOUNT}' no existe o no es un directorio."
[ ! -w "$SD_MOUNT" ]     && die "Sin permisos de escritura en '${SD_MOUNT}'. Intentá con sudo."

# Verificar que es un punto de montaje real (no el mismo disco)
MOUNT_DEV=$(findmnt -n -o SOURCE "$SD_MOUNT" 2>/dev/null || echo "")
ROOT_DEV=$(findmnt -n -o SOURCE / 2>/dev/null || echo "")
if [ -n "$MOUNT_DEV" ] && [ "$MOUNT_DEV" = "$ROOT_DEV" ]; then
  warn "La ruta '${SD_MOUNT}' parece estar en el mismo disco que el sistema."
  echo -ne "  ${YELLOW}?${RESET}  ¿Continuar de todas formas? [s/N]: "
  read -r CONFIRM
  [[ ! "$CONFIRM" =~ ^[sSyY]$ ]] && die "Backup cancelado."
fi

ok "Destino confirmado: ${BOLD}${SD_MOUNT}${RESET}"

# ══════════════════════════════════════════════════════════════════════════════
#  PASO 2 — VERIFICAR ESPACIO
# ══════════════════════════════════════════════════════════════════════════════
title "📊 Paso 2 · Verificando espacio disponible"

# Tamaño del origen (excluyendo carpetas grandes que se saltearán)
EXCLUIR_CALCULO=(
  --exclude="node_modules/"
  --exclude=".cache/"
  --exclude=".npm/"
  --exclude="snap/"
  --exclude=".local/share/Trash/"
  --exclude=".local/share/recently-used.xbel"
  --exclude=".thumbnails/"
  --exclude=".local/share/thumbnails/"
  --exclude="*.tmp"
  --exclude="corecro/reports/"
)

info "Calculando tamaño del origen (puede tomar unos segundos)..."
ORIGEN_BYTES=$(du -sxB1 "${EXCLUIR_CALCULO[@]}" "$ORIGEN" 2>/dev/null | awk '{print $1}' || echo 0)
ORIGEN_HUMAN=$(numfmt --to=iec "$ORIGEN_BYTES" 2>/dev/null || echo "?")

SD_AVAIL_BYTES=$(df -B1 "$SD_MOUNT" | tail -1 | awk '{print $4}')
SD_AVAIL_HUMAN=$(df -h  "$SD_MOUNT" | tail -1 | awk '{print $4}')
SD_TOTAL_HUMAN=$(df -h  "$SD_MOUNT" | tail -1 | awk '{print $2}')

echo ""
echo -e "   Origen:     ${BOLD}${ORIGEN}${RESET}"
echo -e "   Tamaño:     ${CYAN}${ORIGEN_HUMAN}${RESET} (excluyendo caché y node_modules)"
echo -e "   SD total:   ${CYAN}${SD_TOTAL_HUMAN}${RESET}"
echo -e "   SD libre:   ${CYAN}${SD_AVAIL_HUMAN}${RESET}"
echo ""

# Margen de seguridad: 500 MB extra
MARGEN=$((500 * 1024 * 1024))
if [ "$ORIGEN_BYTES" -gt $((SD_AVAIL_BYTES - MARGEN)) ]; then
  die "Espacio insuficiente en la SD.\n   Necesitás: ${ORIGEN_HUMAN}  │  Disponible: ${SD_AVAIL_HUMAN}"
fi
ok "Espacio suficiente en la SD. ✓"

# ══════════════════════════════════════════════════════════════════════════════
#  PASO 3 — CARPETA DE DESTINO
# ══════════════════════════════════════════════════════════════════════════════
title "📁 Paso 3 · Preparando carpeta de destino"

DESTINO="${SD_MOUNT}/backup_ariel/${TIMESTAMP}"
mkdir -p "$DESTINO"
ok "Carpeta creada: ${BOLD}${DESTINO}${RESET}"

# ══════════════════════════════════════════════════════════════════════════════
#  PASO 4 — CONFIRMACIÓN FINAL
# ══════════════════════════════════════════════════════════════════════════════
hr
echo ""
echo -e "  ${BOLD}Resumen del backup:${RESET}"
echo ""
echo -e "   ${GREEN}Origen  ${RESET}→  ${BOLD}${ORIGEN}${RESET}  (${ORIGEN_HUMAN})"
echo -e "   ${GREEN}Destino ${RESET}→  ${BOLD}${DESTINO}${RESET}"
echo ""
echo -e "   ${DIM}Se excluirán (para ahorrar espacio):${RESET}"
echo -e "   ${DIM}  · node_modules/   · .cache/   · .npm/   · snap/${RESET}"
echo -e "   ${DIM}  · Papelera        · Miniaturas · *.tmp${RESET}"
echo -e "   ${DIM}  · corecro/reports/ (respaldados en GitHub releases)${RESET}"
echo ""
[ "$DRY_RUN" = false ] && \
  warn "Esta operación puede tardar varios minutos dependiendo del tamaño."
echo ""

if [ "$DRY_RUN" = false ]; then
  echo -ne "  ${YELLOW}?${RESET}  ¿Iniciar el backup ahora? [S/n]: "
  read -r CONFIRM_BACKUP
  [[ "$CONFIRM_BACKUP" =~ ^[nN]$ ]] && { warn "Backup cancelado por el usuario."; exit 0; }
fi

# ══════════════════════════════════════════════════════════════════════════════
#  PASO 5 — EJECUTAR RSYNC CON PROGRESO
# ══════════════════════════════════════════════════════════════════════════════
title "🚀 Paso 4 · Ejecutando backup"

TIEMPO_INICIO=$(date +%s)

RSYNC_OPTS=(
  -avh                       # archivo, verbose, human-readable
  --progress                 # progreso por archivo
  --stats                    # estadísticas al final
  --human-readable           # tamaños legibles
  --one-file-system          # no cruzar sistemas de archivos
  --exclude="node_modules/"
  --exclude=".cache/"
  --exclude=".npm/"
  --exclude=".local/share/Trash/"
  --exclude=".local/share/recently-used.xbel"
  --exclude=".thumbnails/"
  --exclude=".local/share/thumbnails/"
  --exclude="snap/"
  --exclude="*.tmp"
  --exclude="*.log"
  --exclude=".next/"         # builds de Next.js (regenerables)
  --exclude="__pycache__/"
  --exclude=".DS_Store"
  --exclude="Thumbs.db"
  --exclude="corecro/reports/"  # reportes del bot (subidos a GitHub releases)
)

[ "$DRY_RUN" = true ] && RSYNC_OPTS+=("--dry-run")

# Archivo de log en la SD
LOG_FILE="${SD_MOUNT}/backup_ariel/backup_${TIMESTAMP}.log"

echo -e "  ${DIM}Log guardándose en: ${LOG_FILE}${RESET}"
echo ""
hr
echo ""

# rsync con progreso en terminal Y log en archivo
set +e
rsync "${RSYNC_OPTS[@]}" \
  "$ORIGEN/" \
  "$DESTINO/" \
  2>&1 | tee "$LOG_FILE"
RSYNC_EXIT=${PIPESTATUS[0]}
set -e

echo ""
hr

# ══════════════════════════════════════════════════════════════════════════════
#  PASO 6 — RESUMEN FINAL
# ══════════════════════════════════════════════════════════════════════════════
title "📋 Resumen final"

TIEMPO_FIN=$(date +%s)
SEGUNDOS=$((TIEMPO_FIN - TIEMPO_INICIO))
MINUTOS=$((SEGUNDOS / 60))
SEGS_REST=$((SEGUNDOS % 60))

if [ "$RSYNC_EXIT" -eq 0 ]; then
  ok "Backup completado ${DRY_RUN:+[DRY-RUN] }exitosamente."
elif [ "$RSYNC_EXIT" -eq 23 ] || [ "$RSYNC_EXIT" -eq 24 ]; then
  warn "Backup completado con advertencias (archivos en uso o sin permisos). Código: $RSYNC_EXIT"
else
  err "Rsync terminó con error. Código de salida: $RSYNC_EXIT"
  err "Revisá el log: ${LOG_FILE}"
fi

echo ""
echo -e "   Tiempo transcurrido:  ${BOLD}${MINUTOS}m ${SEGS_REST}s${RESET}"
echo ""
echo -e "   Destino:   ${CYAN}${DESTINO}${RESET}"
echo -e "   Log:       ${CYAN}${LOG_FILE}${RESET}"
echo ""

# Tamaño real copiado
if [ "$DRY_RUN" = false ] && [ -d "$DESTINO" ]; then
  COPIADO=$(du -sh "$DESTINO" 2>/dev/null | awk '{print $1}')
  SD_LIBRE_POST=$(df -h "$SD_MOUNT" | tail -1 | awk '{print $4}')
  echo -e "   Tamaño copiado:    ${BOLD}${COPIADO}${RESET}"
  echo -e "   Espacio libre SD:  ${BOLD}${SD_LIBRE_POST}${RESET}"
fi

echo ""

# Historial de backups en la SD
BACKUPS_PREVIOS=$(find "${SD_MOUNT}/backup_ariel/" -maxdepth 1 -type d -name "20*" 2>/dev/null | sort)
if [ -n "$BACKUPS_PREVIOS" ]; then
  echo -e "  ${DIM}Backups guardados en la SD:${RESET}"
  while IFS= read -r dir; do
    FECHA=$(basename "$dir")
    TAM=$(du -sh "$dir" 2>/dev/null | awk '{print $1}')
    if [ "$dir" = "$DESTINO" ]; then
      echo -e "   ${GREEN}→ ${FECHA}  (${TAM})  ← este${RESET}"
    else
      echo -e "   ${DIM}  ${FECHA}  (${TAM})${RESET}"
    fi
  done <<< "$BACKUPS_PREVIOS"
fi

echo ""
hr
echo ""

exit "$RSYNC_EXIT"
