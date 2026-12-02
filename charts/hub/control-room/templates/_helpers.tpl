{{/*
Control-room helpers.
*/}}
{{- define "control-room.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Name of the Secret holding the Gateway admin password.

Mirrors the subchart's own ignition.gateway.gatewayAdminSecret so the two
cannot drift: renaming fullnameOverride, or pointing commissioning at an
existing Secret, used to leave the trial-reset job mounting a Secret that
no longer existed, and a job whose only symptom is a CreateContainerConfigError
every half hour is not noticed until the trial has already lapsed.
*/}}
{{- define "control-room.adminSecretName" -}}
{{- if .Values.trialReset.adminSecretName -}}
{{- .Values.trialReset.adminSecretName -}}
{{- else if .Values.ignition.commissioning.auth.existingSecret -}}
{{- .Values.ignition.commissioning.auth.existingSecret -}}
{{- else -}}
{{- printf "%s-gateway-admin-password" (.Values.ignition.fullnameOverride | default .Release.Name) -}}
{{- end -}}
{{- end -}}

{{/*
Key inside that Secret. The subchart lets this be renamed, and a wrong key
mounts an empty file, which the Gateway answers with a plain 401 that reads
exactly like a wrong password.
*/}}
{{- define "control-room.adminSecretKey" -}}
{{- .Values.ignition.commissioning.auth.adminPasswordKey | default "gateway-admin-password" -}}
{{- end -}}

{{/*
Base URL the in-cluster jobs use to reach the Gateway.
*/}}
{{- define "control-room.gatewayUrl" -}}
{{- if .Values.trialReset.gatewayUrl -}}
{{- .Values.trialReset.gatewayUrl -}}
{{- else -}}
{{- printf "http://%s.%s.svc.cluster.local:%v" .Values.httpService.name .Release.Namespace .Values.httpService.port -}}
{{- end -}}
{{- end -}}
