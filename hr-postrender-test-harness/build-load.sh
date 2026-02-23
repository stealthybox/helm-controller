#!/usr/bin/env zsh
cd ..; make docker-build && kind load docker-image --name hr-postrender-3 $IMG
