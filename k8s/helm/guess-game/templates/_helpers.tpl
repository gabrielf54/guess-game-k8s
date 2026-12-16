{{- define "guess-game.name" -}}
{{- .Release.Name | trunc 40 | trimSuffix "-" -}}
{{- end -}}

{{- define "guess-game.labels" -}}
app.kubernetes.io/part-of: guess-game
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
{{- end -}}

{{/* seletor de um componente: include "guess-game.selector" (list . "backend") */}}
{{- define "guess-game.selector" -}}
{{- $root := index . 0 -}}
app.kubernetes.io/instance: {{ $root.Release.Name }}
app.kubernetes.io/component: {{ index . 1 }}
{{- end -}}

{{- define "guess-game.postgresHost" -}}
{{ include "guess-game.name" . }}-postgres
{{- end -}}

{{- define "guess-game.backendHost" -}}
{{ include "guess-game.name" . }}-backend
{{- end -}}
