#!/bin/bash
systemctl stop gpsd.socket gpsd.service
sleep 1
ubxtool -f /dev/ttyAML1 -s 9600 -P 18.00 -d GLONASS
sleep 1
ubxtool -f /dev/ttyAML1 -s 9600 -P 18.00 -p NMEA410
sleep 1
ubxtool -f /dev/ttyAML1 -s 9600 -P 18.00 -e GPS
sleep 1
ubxtool -f /dev/ttyAML1 -s 9600 -P 18.00 -e GALILEO
sleep 1
ubxtool -f /dev/ttyAML1 -s 9600 -P 18.00 -e SBAS
sleep 1
ubxtool -f /dev/ttyAML1 -s 9600 -P 18.00 -p MODEL,2
sleep 1
ubxtool -f /dev/ttyAML1 -s 9600 -P 18.00 -e MON-HW
sleep 1
ubxtool -f /dev/ttyAML1 -s 9600 -P 18.00 -p SAVE
sleep 1
systemctl start gpsd.service
