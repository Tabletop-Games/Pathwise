import { SitePage } from './SitePage';

export default function Home() {
  return <SitePage
    title="Connect every tile"
    subtitle="An Android puzzle game by Tabletop Games"
    intro="Start at 1. Draw a single path through the numbered checkpoints in order, covering every tile exactly once."
    sections={[
      { id: 'how-to-play', title: 'Try the first puzzle', body: <p>Look at the board above. The path has just passed 3. Can you reach 4, 5 and 6 without leaving a tile behind? Try visiting the top left corner before you turn toward 4.</p> },
      { id: 'play', title: 'Choose a challenge', body: <p>Work through the campaign at your own pace, take on the Daily Challenge or race the clock in Time Attack. You can play installed levels offline and optionally sync progress with Google Play Games.</p> },
      { id: 'help', title: 'Help and information', body: <>
        <p>For help with a puzzle, purchase or saved game, email <a href="mailto:shenmareparas@gmail.com">shenmareparas@gmail.com</a>.</p>
        <p>Read the <a href="/Pathwise/privacy-policy.html">Privacy Policy</a> to learn about your data or the <a href="/Pathwise/terms-of-service.html">Terms of Service</a> for the rules of play and purchases.</p>
      </> },
    ]}/>;
}
