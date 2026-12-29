import { SitePage } from '../SitePage';
import { sections } from '../sections';
import { content } from '../content';

export const metadata = {
  title: 'Privacy Policy · Pathwise',
  description: 'How Pathwise stores your progress, uses Google services and handles your privacy choices.',
};

export default function Privacy() {
  return <SitePage title="Privacy Policy"
    subtitle={<>Effective <time dateTime="2026-12-24">December 24, 2026</time></>}
    intro="Pathwise is an Android puzzle game by Paras Shenmare (Tabletop Games). Here’s what stays on your device, what other services receive, and how you can manage your data."
    sections={sections.map((section, i) => ({ ...section, body: content[i] }))}/>;
}
