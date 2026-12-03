# Project Report

This repository contains my report for a project that aims to identify the best
schedulers for fuzzing ordering and atomicity bugs in a virtio split virtqueue.
In the spirit of my network modeling class, I require analytical models that
find the exact probability of finding each bug under each scheduler, and use my
harness to validate those.

Click [here](./artifacts/report.pdf) to read the report in its current form.

## Building

On every push to master, typst builds the doc and stores it in `artifacts/report.pdf`.

## AI Use

I use Claude to generate some figures within my reports. The prompts I use to get
the figures are stored within `report.typ` above the generated figure. I really
would like to get better at doing those by hand but it will (probably) require
more effort than it's worth at the moment.

## Related

The presentation for this project is located
[here](https://github.com/jdeinum/641_virtqueue_testing_presentation).

The sans-io state machine for this project is currently
[here](https://github.com/jdeinum/virtio), however there are currently two
implementations there, so some cleanup is due soon.
