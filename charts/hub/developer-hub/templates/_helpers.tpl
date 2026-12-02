{{/*
The techdocs-ref annotation for one entity.

A url: reference rather than dir:. because the catalog is mounted from a
ConfigMap: a ConfigMap key cannot contain a slash, so there is no per-entity
directory beside the catalog file for dir:. to point at. The Hub clones the
documentation from the repository instead, which it can do because each
entity gets its own mkdocs site under docs/techdocs.

Entities without a matching site must not carry this annotation: TechDocs
then reports the documentation as missing rather than absent.
*/}}
{{- define "developer-hub.techdocs" -}}
{{- $root := .root -}}
{{- $td := $root.Values.techdocs -}}
backstage.io/techdocs-ref: {{ printf "url:%s/tree/%s/%s/%s" $td.repoURL $td.branch $td.path .name | quote }}
{{- end -}}
