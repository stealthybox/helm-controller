#!/usr/bin/env zsh
./test.sh podinfo cpu |& tee spew-obj.log;
grep ' Kind:OCIRepo' spew-obj.log | sed 's,(0x..........),,g' >! objs.log
