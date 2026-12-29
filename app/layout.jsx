import { RootProvider } from 'fumadocs-ui/provider/next';
import './style.css';

export const metadata = {
  title: 'Pathwise · Tabletop Games',
  description: 'Draw one continuous path through every tile in Pathwise, a puzzle game for Android.',
  icons: { icon: '/Pathwise/icon.png' },
};

export default function Layout({ children }) {
  return <html lang="en" suppressHydrationWarning>
    <body>
      <RootProvider search={{ enabled: false }}>
        {children}
      </RootProvider>
    </body>
  </html>;
}
