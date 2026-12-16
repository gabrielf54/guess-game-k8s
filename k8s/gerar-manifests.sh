#!/bin/sh
# Gera k8s/manifests/guess-game.yaml a partir do chart Helm, para instalar sem Helm:
#   kubectl apply -f k8s/manifests/
# Rode de novo sempre que mudar o chart ou o values.yaml.
set -e
cd "$(dirname "$0")"
{
  echo "# GERADO por k8s/gerar-manifests.sh a partir de k8s/helm/guess-game. Não edite à mão."
  helm template guess-game helm/guess-game --namespace guess-game
} > manifests/guess-game.yaml
echo "manifests/guess-game.yaml atualizado"
