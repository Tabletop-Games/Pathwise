import { RootProvider } from 'fumadocs-ui/provider/next';
import { Flux } from './Flux';
import './style.css';

export const metadata = {
  title: 'Privacy Policy · Pathwise',
  description: 'How Pathwise stores your progress, uses Google services and handles your privacy choices.',
  icons: { icon: '/Pathwise/icon.png' },
};

export default function Layout({ children }) {
  return <html lang="en" suppressHydrationWarning>
    <body>
      <RootProvider search={{ enabled: false }}>
        <Flux>{children}</Flux>
      </RootProvider>
    </body>
  </html>;
}
