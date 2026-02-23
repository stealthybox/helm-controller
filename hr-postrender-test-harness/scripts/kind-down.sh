#!/usr/bin/env bash

# Copyright 2023 Stefan Prodan
# SPDX-License-Identifier: Apache-2.0

set -o errexit

cluster_name="hr-postrender-3"
reg_name='hr-postrender-registry'

kind delete cluster --name ${cluster_name}

docker rm -f ${reg_name}
