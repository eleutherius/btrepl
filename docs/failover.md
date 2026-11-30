# Failover

<figure class="bt-chart">
<div class="bt-chart__scroll">
<svg viewBox="0 0 640 190" role="img" aria-labelledby="bt-chart-failover-title bt-chart-failover-desc">
<title id="bt-chart-failover-title">Promoting a slave after the master is lost</title>
<desc id="bt-chart-failover-desc">The master takes snapshots at 10:00, 11:00 and 12:00 and is lost at about 12:10 while sending 12:00, so that receive is cut off. Slave A has 10:00 and 11:00 complete. At about 12:40 btrepl standalone promotes 11:00 to a writable subvolume.</desc>
<g class="grid">
<line x1="150" y1="38" x2="150" y2="166"/>
<line x1="270" y1="38" x2="270" y2="166"/>
<line x1="390" y1="38" x2="390" y2="166"/>
<line x1="510" y1="38" x2="510" y2="166"/>
</g>
<text class="time" x="0" y="26">UTC</text>
<text class="time" x="150" y="26" text-anchor="middle">10:00</text>
<text class="time" x="270" y="26" text-anchor="middle">11:00</text>
<text class="time" x="390" y="26" text-anchor="middle">12:00</text>
<text class="time" x="510" y="26" text-anchor="middle">13:00</text>
<text class="station" x="0" y="72">master</text>
<text class="station" x="0" y="152">slave A</text>
<path class="track" d="M84 66H410"/>
<path class="track track--lost" d="M404 60l12 12M416 60l-12 12"/>
<path class="track" d="M84 146H470"/>
<path class="track track--writable" d="M470 146H632"/>
<path class="track" d="M470 132V160"/>
<path class="send" d="M150 66L168 146"/>
<path class="send" d="M270 66L288 146"/>
<path class="send send--cut" d="M390 66L410 119"/>
<circle class="promoted" cx="288" cy="146" r="10.5"/>
<circle class="snap" cx="150" cy="66" r="5.5"/>
<circle class="snap" cx="270" cy="66" r="5.5"/>
<circle class="snap" cx="390" cy="66" r="5.5"/>
<circle class="snap" cx="168" cy="146" r="5.5"/>
<circle class="snap" cx="288" cy="146" r="5.5"/>
<text class="note" x="426" y="71">master lost</text>
<text class="note note--quiet note--wide" x="402" y="132" text-anchor="end">receive cut off</text>
<text class="note" x="288" y="176" text-anchor="middle">promoted</text>
<text class="note cmd" x="478" y="124">btrepl standalone</text>
<text class="note note--quiet" x="551" y="176" text-anchor="middle">writable subvolume</text>
</svg>
</div>
<figcaption>The master is lost at 12:10, in the middle of sending the 12:00 snapshot. <code>btrepl standalone</code> on slave A skips the interrupted receive and promotes 11:00, the latest complete snapshot, to a writable subvolume.</figcaption>
</figure>

## Promoting a slave

On the slave node:

```bash
# Install btrepl and copy the master config, then:
btrepl standalone
```

This stops the timer and the daemon, and replaces each subvolume with a writable snapshot of its latest complete received snapshot. Snapshots left by an interrupted receive are skipped. The writable snapshot is created next to the existing subvolume first and then swapped in, so if a step fails the existing subvolume stays in place. The node is now fully independent.
