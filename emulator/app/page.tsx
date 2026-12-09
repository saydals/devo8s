'use client';

import { useState } from 'react';
import dynamic from 'next/dynamic';
import Dashboard from '@/components/Dashboard';
import ChannelPanel from '@/components/ChannelPanel';
import UartMonitor from '@/components/UartMonitor';
import LinkGraph from '@/components/LinkGraph';
import ModuleBay from '@/components/ModuleBay';

const Transmitter = dynamic(() => import('@/components/Transmitter'), { ssr: false });

type Tab = 'channels' | 'uart' | 'link' | 'modules';

export default function Home() {
  const [tab, setTab] = useState<Tab>('channels');

  const tabs: { id: Tab; label: string }[] = [
    { id: 'channels', label: 'Channels' },
    { id: 'uart', label: 'UART1' },
    { id: 'link', label: 'ELRS Link' },
    { id: 'modules', label: 'Module Bay' },
  ];

  return (
    <main className="app">
      <Dashboard />
      <div className="app-main">
        <div className="app-tx">
          <Transmitter />
        </div>
        <div className="app-side">
          <div className="tabs">
            {tabs.map((t) => (
              <button
                key={t.id}
                className={`tab ${tab === t.id ? 'tab--active' : ''}`}
                onClick={() => setTab(t.id)}
              >
                {t.label}
              </button>
            ))}
          </div>
          <div className="app-side-body">
            {tab === 'channels' && <ChannelPanel />}
            {tab === 'uart' && <UartMonitor />}
            {tab === 'link' && <LinkGraph />}
            {tab === 'modules' && <ModuleBay />}
          </div>
        </div>
      </div>
      <footer className="app-footer">
        Emulation reference: saydals/devo8s (Deviation firmware, devo8 target) — CRSF engine ported
        from src/protocol/crsf_uart.c · 4-in-1 protocol table from src/protocol/protocol.h ·
        menu tree from src/pages/320x240x16/pagelist.h. Sticks and switches are display-only;
        navigation and settings run through the panel buttons.
      </footer>
    </main>
  );
}
