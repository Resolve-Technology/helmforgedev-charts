{{/* SPDX-License-Identifier: Apache-2.0 */}}
{{- define "kafka.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "kafka.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name (include "kafka.name" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{- define "kafka.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" -}}
{{- end -}}

{{- define "kafka.labels" -}}
helm.sh/chart: {{ include "kafka.chart" . }}
{{ include "kafka.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: helmforge
{{- with .Values.commonLabels }}
{{ toYaml . }}
{{- end }}
{{- end -}}

{{- define "kafka.selectorLabels" -}}
app.kubernetes.io/name: {{ include "kafka.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "kafka.serviceAccountName" -}}
{{- if .Values.serviceAccount.create -}}
{{- default (include "kafka.fullname" .) .Values.serviceAccount.name -}}
{{- else -}}
{{- default "default" .Values.serviceAccount.name -}}
{{- end -}}
{{- end -}}

{{- define "kafka.image" -}}
{{- printf "%s:%s" .Values.image.repository .Values.image.tag -}}
{{- end -}}

{{- define "kafka.listenerProtocolMap" -}}
{{- printf "CLIENT:%s,CONTROLLER:%s,INTERNAL:%s" (default "PLAINTEXT" .Values.listeners.client.protocol | upper) (default "PLAINTEXT" .Values.listeners.controller.protocol | upper) (default "PLAINTEXT" .Values.listeners.interBroker.protocol | upper) -}}
{{- end -}}

{{- define "kafka.kafkaOpts" -}}
{{- $opts := list -}}
{{- if .Values.metrics.enabled -}}
{{- $opts = append $opts (printf "-javaagent:/opt/jmx-exporter/jmx_prometheus_javaagent.jar=%v:/etc/jmx-exporter/config.yaml" .Values.metrics.port) -}}
{{- end -}}
{{- if and .Values.security.sasl.enabled .Values.security.sasl.kafkaOpts -}}
{{- $opts = append $opts .Values.security.sasl.kafkaOpts -}}
{{- end -}}
{{- join " " $opts -}}
{{- end -}}

{{- define "kafka.securityEnv" -}}
{{- if and .Values.security.tls.enabled .Values.security.tls.passwordsExistingSecret }}
- name: KAFKA_TLS_KEYSTORE_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ .Values.security.tls.passwordsExistingSecret | quote }}
      key: {{ .Values.security.tls.keystorePasswordKey | quote }}
- name: KAFKA_TLS_TRUSTSTORE_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ .Values.security.tls.passwordsExistingSecret | quote }}
      key: {{ .Values.security.tls.truststorePasswordKey | quote }}
{{- end }}
{{- if .Values.security.sasl.scramBootstrap.enabled }}
{{- range $i, $user := .Values.security.sasl.scramBootstrap.users }}
- name: {{ printf "KAFKA_SCRAM_BOOTSTRAP_PASSWORD_%d" $i }}
  valueFrom:
    secretKeyRef:
      name: {{ $.Values.security.sasl.scramBootstrap.existingSecret | quote }}
      key: {{ $user.passwordKey | quote }}
{{- end }}
{{- end }}
{{- end -}}

{{- define "kafka.scramBootstrapPrepare" -}}
{{- if .Values.security.sasl.scramBootstrap.enabled }}
{{- range $i, $user := .Values.security.sasl.scramBootstrap.users }}
      scram_bootstrap_password_{{ $i }}="${KAFKA_SCRAM_BOOTSTRAP_PASSWORD_{{ $i }}%%,*}"
      if [ -z "${scram_bootstrap_password_{{ $i }}}" ]; then
        echo "SCRAM bootstrap password for user {{ $user.name }} is empty" >&2
        exit 1
      fi
{{- end }}
{{- end }}
{{- end -}}

{{- define "kafka.scramBootstrapFormatArgs" -}}
{{- range $i, $user := .Values.security.sasl.scramBootstrap.users }}
          --add-scram {{ printf "%s=[name=%s,iterations=%v,password=${scram_bootstrap_password_%d}]" $.Values.security.sasl.scramBootstrap.mechanism $user.name $.Values.security.sasl.scramBootstrap.iterations $i | quote }} \
{{ end }}
{{- end -}}

{{- define "kafka.brokerReadinessEnv" -}}
{{- $readiness := .Values.probes.broker.readiness -}}
{{- if eq (default "kafkaApiVersions" $readiness.type) "kafkaApiVersions" }}
{{- $probe := $readiness.kafkaApiVersions -}}
{{- $protocol := default "PLAINTEXT" $probe.securityProtocol | upper -}}
{{- if hasPrefix "SASL" $protocol }}
- name: KAFKA_PROBE_USERNAME
  value: {{ default "" $probe.username | quote }}
{{- if and $probe.passwordSecretRef.name $probe.passwordSecretRef.key }}
- name: KAFKA_PROBE_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ $probe.passwordSecretRef.name | quote }}
      key: {{ $probe.passwordSecretRef.key | quote }}
{{- end }}
{{- end }}
{{- if contains "SSL" $protocol }}
{{- if and $probe.truststorePasswordSecretRef.name $probe.truststorePasswordSecretRef.key }}
- name: KAFKA_PROBE_TRUSTSTORE_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ $probe.truststorePasswordSecretRef.name | quote }}
      key: {{ $probe.truststorePasswordSecretRef.key | quote }}
{{- end }}
{{- end }}
{{- end }}
{{- end -}}

{{- define "kafka.securityVolumeMounts" -}}
{{- if .Values.security.tls.enabled }}
- name: kafka-tls
  mountPath: {{ .Values.security.tls.mountPath | quote }}
  readOnly: true
{{- end }}
{{- if .Values.security.sasl.enabled }}
- name: kafka-jaas
  mountPath: {{ .Values.security.sasl.jaasMountPath | quote }}
  readOnly: true
{{- end }}
{{- end -}}

{{- define "kafka.securityVolumes" -}}
{{- if .Values.security.tls.enabled }}
- name: kafka-tls
  secret:
    secretName: {{ .Values.security.tls.existingSecret | quote }}
    items:
      - key: {{ .Values.security.tls.keystoreKey | quote }}
        path: {{ .Values.security.tls.keystoreKey | quote }}
      - key: {{ .Values.security.tls.truststoreKey | quote }}
        path: {{ .Values.security.tls.truststoreKey | quote }}
{{- end }}
{{- if .Values.security.sasl.enabled }}
- name: kafka-jaas
  secret:
    secretName: {{ .Values.security.sasl.jaasExistingSecret | quote }}
    items:
      - key: {{ .Values.security.sasl.jaasKey | quote }}
        path: kafka_server_jaas.conf
{{- end }}
{{- end -}}

{{- define "kafka.brokerReadinessProbe" -}}
{{- $readiness := .Values.probes.broker.readiness -}}
readinessProbe:
{{ if eq (default "kafkaApiVersions" $readiness.type) "tcpSocket" }}
  tcpSocket:
    port: {{ default "client" $readiness.tcpSocket.port }}
{{ else if eq (default "kafkaApiVersions" $readiness.type) "kafkaApiVersions" }}
{{- $probe := $readiness.kafkaApiVersions }}
{{- $protocol := default "PLAINTEXT" $probe.securityProtocol | upper }}
{{- $bootstrapServer := default (printf "localhost:%v" .Values.listeners.client.port) $probe.bootstrapServer }}
  exec:
    command:
      - /bin/sh
      - -ec
      - |
        props="/tmp/probe-client.properties"
        escape_jaas() {
          printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
        }
        umask 077
        {
          printf '%s\n' 'security.protocol={{ $protocol }}'
{{- if hasPrefix "SASL" $protocol }}
          probe_username="$(escape_jaas "${KAFKA_PROBE_USERNAME:-}")"
          probe_password="$(escape_jaas "${KAFKA_PROBE_PASSWORD:-}")"
          printf '%s\n' 'sasl.mechanism={{ default "SCRAM-SHA-512" $probe.saslMechanism }}'
          printf 'sasl.jaas.config=org.apache.kafka.common.security.scram.ScramLoginModule required username="%s" password="%s";\n' "${probe_username}" "${probe_password}"
{{- end }}
{{- if contains "SSL" $protocol }}
{{- with $probe.truststoreLocation }}
          printf '%s\n' 'ssl.truststore.location={{ . }}'
{{- end }}
          printf 'ssl.truststore.password=%s\n' "${KAFKA_PROBE_TRUSTSTORE_PASSWORD:-}"
{{- end }}
        } > "${props}"
        KAFKA_OPTS= /opt/kafka/bin/kafka-broker-api-versions.sh \
          --bootstrap-server {{ $bootstrapServer | quote }} \
          --command-config "${props}" >/dev/null 2>&1
{{ else }}
{{- fail "probes.broker.readiness.type must be tcpSocket or kafkaApiVersions" }}
{{ end }}
  initialDelaySeconds: {{ $readiness.initialDelaySeconds }}
  periodSeconds: {{ $readiness.periodSeconds }}
  timeoutSeconds: {{ $readiness.timeoutSeconds }}
  failureThreshold: {{ $readiness.failureThreshold }}
{{- end -}}

{{- define "kafka.kraftSecretName" -}}
{{- if .Values.kraft.existingSecret -}}
{{- .Values.kraft.existingSecret -}}
{{- else -}}
{{- printf "%s-kraft" (include "kafka.fullname" .) -}}
{{- end -}}
{{- end -}}

{{- define "kafka.scriptsConfigMapName" -}}
{{- printf "%s-scripts" (include "kafka.fullname" .) -}}
{{- end -}}

{{- define "kafka.metricsConfigMapName" -}}
{{- printf "%s-metrics" (include "kafka.fullname" .) -}}
{{- end -}}

{{- define "kafka.clientServiceName" -}}
{{- printf "%s" (include "kafka.fullname" .) -}}
{{- end -}}

{{- define "kafka.singleHeadlessServiceName" -}}
{{- printf "%s-headless" (include "kafka.fullname" .) -}}
{{- end -}}

{{- define "kafka.controllerHeadlessServiceName" -}}
{{- printf "%s-controller-headless" (include "kafka.fullname" .) -}}
{{- end -}}

{{- define "kafka.brokerHeadlessServiceName" -}}
{{- printf "%s-broker-headless" (include "kafka.fullname" .) -}}
{{- end -}}

{{- define "kafka.singleStatefulSetName" -}}
{{- printf "%s" (include "kafka.fullname" .) -}}
{{- end -}}

{{- define "kafka.controllerStatefulSetName" -}}
{{- printf "%s-controller" (include "kafka.fullname" .) -}}
{{- end -}}

{{- define "kafka.brokerStatefulSetName" -}}
{{- printf "%s-broker" (include "kafka.fullname" .) -}}
{{- end -}}

{{- define "kafka.singleMetricsServiceName" -}}
{{- printf "%s-metrics" (include "kafka.fullname" .) -}}
{{- end -}}

{{- define "kafka.controllerMetricsServiceName" -}}
{{- printf "%s-controller-metrics" (include "kafka.fullname" .) -}}
{{- end -}}

{{- define "kafka.brokerMetricsServiceName" -}}
{{- printf "%s-broker-metrics" (include "kafka.fullname" .) -}}
{{- end -}}

{{- define "kafka.internalReplicationFactor" -}}
{{- if eq .Values.architecture "cluster" -}}
{{- if eq (.Values.cluster.brokers.replicaCount | int) 0 -}}
{{- min 3 (.Values.cluster.controllers.replicaCount | int) -}}
{{- else -}}
{{- min 3 (.Values.cluster.brokers.replicaCount | int) -}}
{{- end -}}
{{- else -}}
1
{{- end -}}
{{- end -}}

{{- define "kafka.minInSyncReplicas" -}}
{{- if eq .Values.architecture "cluster" -}}
{{- .Values.cluster.minInSyncReplicas | int -}}
{{- else -}}
1
{{- end -}}
{{- end -}}

{{- define "kafka.clusterId" -}}
{{- $secretName := include "kafka.kraftSecretName" . -}}
{{- if .Values.kraft.existingSecret -}}
{{- "" -}}
{{- else if .Values.kraft.clusterId -}}
{{- .Values.kraft.clusterId -}}
{{- else -}}
{{- $existing := lookup "v1" "Secret" .Release.Namespace $secretName -}}
{{- if $existing -}}
{{- index $existing.data .Values.kraft.existingSecretClusterIdKey | b64dec -}}
{{- else -}}
{{- randAlphaNum 22 -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "kafka.controllerDirectoryId" -}}
{{- $root := .root -}}
{{- $index := .index | int -}}
{{- $key := printf "%s-%d-directory-id" $root.Values.kraft.existingSecretControllerDirectoryIdPrefix $index -}}
{{- $secretName := include "kafka.kraftSecretName" $root -}}
{{- if $root.Values.kraft.existingSecret -}}
{{- "" -}}
{{- else -}}
{{- $existing := lookup "v1" "Secret" $root.Release.Namespace $secretName -}}
{{- if $existing -}}
{{- index $existing.data $key | b64dec -}}
{{- else -}}
{{- randAlphaNum 22 -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "kafka.controllerBootstrapServers" -}}
{{- if eq .Values.architecture "cluster" -}}
{{- $name := include "kafka.controllerHeadlessServiceName" . -}}
{{- $count := .Values.cluster.controllers.replicaCount | int -}}
{{- $parts := list -}}
{{- range $i := until $count -}}
{{- $parts = append $parts (printf "%s-%d.%s.%s.svc.%s:%d" (include "kafka.controllerStatefulSetName" $) $i $name $.Release.Namespace $.Values.clusterDomain ($.Values.listeners.controller.port | int)) -}}
{{- end -}}
{{- join "," $parts -}}
{{- else -}}
{{- printf "%s-0.%s.%s.svc.%s:%d" (include "kafka.singleStatefulSetName" .) (include "kafka.singleHeadlessServiceName" .) .Release.Namespace .Values.clusterDomain (.Values.listeners.controller.port | int) -}}
{{- end -}}
{{- end -}}

{{- define "kafka.initialControllers" -}}
{{- $name := include "kafka.controllerHeadlessServiceName" . -}}
{{- $count := .Values.cluster.controllers.replicaCount | int -}}
{{- $parts := list -}}
{{- range $i := until $count -}}
{{- $dir := include "kafka.controllerDirectoryId" (dict "root" $ "index" $i) -}}
{{- $parts = append $parts (printf "%d@%s-%d.%s.%s.svc.%s:%d:%s" $i (include "kafka.controllerStatefulSetName" $) $i $name $.Release.Namespace $.Values.clusterDomain ($.Values.listeners.controller.port | int) $dir) -}}
{{- end -}}
{{- join "," $parts -}}
{{- end -}}

{{- define "kafka.singlePodDns" -}}
{{- printf "%s-0.%s.%s.svc.%s" (include "kafka.singleStatefulSetName" .) (include "kafka.singleHeadlessServiceName" .) .Release.Namespace .Values.clusterDomain -}}
{{- end -}}

{{- define "kafka.validate" -}}
{{- if not (or (eq .Values.architecture "single-broker") (eq .Values.architecture "cluster")) -}}
{{- fail "architecture must be single-broker or cluster" -}}
{{- end -}}
{{- if and (eq .Values.architecture "cluster") (lt (.Values.cluster.controllers.replicaCount | int) 3) -}}
{{- fail "cluster.controllers.replicaCount must be at least 3 for cluster mode" -}}
{{- end -}}
{{- if and (eq .Values.architecture "cluster") (gt (.Values.cluster.brokers.replicaCount | int) 0) (lt (.Values.cluster.brokers.replicaCount | int) 3) -}}
{{- fail "cluster.brokers.replicaCount must be 0 (combined mode: controllers act as brokers) or at least 3 for dedicated-broker mode" -}}
{{- end -}}
{{- if and (eq .Values.architecture "cluster") (gt (.Values.cluster.brokers.replicaCount | int) 0) (gt (.Values.cluster.minInSyncReplicas | int) (.Values.cluster.brokers.replicaCount | int)) -}}
{{- fail "cluster.minInSyncReplicas cannot be greater than cluster.brokers.replicaCount" -}}
{{- end -}}
{{- if and (eq .Values.architecture "cluster") (eq (.Values.cluster.brokers.replicaCount | int) 0) (gt (.Values.cluster.minInSyncReplicas | int) (.Values.cluster.controllers.replicaCount | int)) -}}
{{- fail "cluster.minInSyncReplicas cannot be greater than cluster.controllers.replicaCount in combined mode" -}}
{{- end -}}
{{- $probeType := default "kafkaApiVersions" .Values.probes.broker.readiness.type -}}
{{- if not (or (eq $probeType "tcpSocket") (eq $probeType "kafkaApiVersions")) -}}
{{- fail "probes.broker.readiness.type must be tcpSocket or kafkaApiVersions" -}}
{{- end -}}
{{- if .Values.security.tls.enabled -}}
{{- if not .Values.security.tls.existingSecret -}}
{{- fail "security.tls.existingSecret is required when security.tls.enabled is true" -}}
{{- end -}}
{{- if not .Values.security.tls.passwordsExistingSecret -}}
{{- fail "security.tls.passwordsExistingSecret is required when security.tls.enabled is true" -}}
{{- end -}}
{{- if ne (upper .Values.security.tls.type) "JKS" -}}
{{- fail "security.tls.type currently supports JKS only" -}}
{{- end -}}
{{- end -}}
{{- if .Values.security.sasl.enabled -}}
{{- if not .Values.security.sasl.jaasExistingSecret -}}
{{- fail "security.sasl.jaasExistingSecret is required when security.sasl.enabled is true" -}}
{{- end -}}
{{- if not .Values.security.sasl.jaasKey -}}
{{- fail "security.sasl.jaasKey is required when security.sasl.enabled is true" -}}
{{- end -}}
{{- end -}}
{{- if .Values.security.sasl.scramBootstrap.enabled -}}
{{- if not .Values.security.sasl.scramBootstrap.existingSecret -}}
{{- fail "security.sasl.scramBootstrap.existingSecret is required when security.sasl.scramBootstrap.enabled is true" -}}
{{- end -}}
{{- if lt (len .Values.security.sasl.scramBootstrap.users) 1 -}}
{{- fail "security.sasl.scramBootstrap.users must contain at least one user when security.sasl.scramBootstrap.enabled is true" -}}
{{- end -}}
{{- range $i, $user := .Values.security.sasl.scramBootstrap.users -}}
{{- if not $user.name -}}
{{- fail (printf "security.sasl.scramBootstrap.users[%d].name is required" $i) -}}
{{- end -}}
{{- if not $user.passwordKey -}}
{{- fail (printf "security.sasl.scramBootstrap.users[%d].passwordKey is required" $i) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- if eq $probeType "kafkaApiVersions" -}}
{{- $probe := .Values.probes.broker.readiness.kafkaApiVersions -}}
{{- $protocol := default "PLAINTEXT" $probe.securityProtocol | upper -}}
{{- if and (hasPrefix "SASL" $protocol) (not (and $probe.passwordSecretRef.name $probe.passwordSecretRef.key)) -}}
{{- fail "probes.broker.readiness.kafkaApiVersions.passwordSecretRef.name and key are required for SASL readiness probes" -}}
{{- end -}}
{{- if and (contains "SSL" $protocol) (not (and $probe.truststoreLocation $probe.truststorePasswordSecretRef.name $probe.truststorePasswordSecretRef.key)) -}}
{{- fail "probes.broker.readiness.kafkaApiVersions.truststoreLocation and truststorePasswordSecretRef.name/key are required for SSL readiness probes" -}}
{{- end -}}
{{- end -}}
{{- end -}}
