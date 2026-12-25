const KEY_CONTROLS = new Map([
  ['ArrowLeft', 'left'],
  ['KeyA', 'left'],
  ['ArrowRight', 'right'],
  ['KeyD', 'right'],
  ['ArrowUp', 'jump'],
  ['KeyW', 'jump'],
  ['Space', 'jump']
]);

function isEditable(target) {
  return target instanceof HTMLElement
    && (target.tagName === 'INPUT' || target.tagName === 'TEXTAREA' || target.isContentEditable);
}

export class InputController {
  constructor() {
    this.keys = new Set();
    this.touch = { left: false, right: false, jump: false };

    window.addEventListener('keydown', (event) => {
      const control = KEY_CONTROLS.get(event.code);
      if (!control) {
        return;
      }
      this.keys.add(control);
      if (!isEditable(event.target)) {
        event.preventDefault();
      }
    });

    window.addEventListener('keyup', (event) => {
      const control = KEY_CONTROLS.get(event.code);
      if (control) {
        this.keys.delete(control);
      }
    });

    window.addEventListener('blur', () => this.reset());

    for (const button of document.querySelectorAll('[data-control]')) {
      const control = button.dataset.control;
      const release = () => {
        this.touch[control] = false;
        button.classList.remove('is-pressed');
      };
      button.addEventListener('contextmenu', (event) => event.preventDefault());
      button.addEventListener('pointerdown', (event) => {
        event.preventDefault();
        button.setPointerCapture(event.pointerId);
        this.touch[control] = true;
        button.classList.add('is-pressed');
      });
      button.addEventListener('pointerup', release);
      button.addEventListener('pointercancel', release);
      button.addEventListener('lostpointercapture', release);
    }
  }

  sample() {
    const gamepads = navigator.getGamepads?.() ?? [];
    const gamepad = Array.from(gamepads).find(Boolean);
    const axis = gamepad?.axes[0] ?? 0;

    return {
      left: this.keys.has('left') || this.touch.left || axis < -0.35 || Boolean(gamepad?.buttons[14]?.pressed),
      right: this.keys.has('right') || this.touch.right || axis > 0.35 || Boolean(gamepad?.buttons[15]?.pressed),
      jump: this.keys.has('jump') || this.touch.jump || Boolean(gamepad?.buttons[0]?.pressed)
    };
  }

  reset() {
    this.keys.clear();
    this.touch.left = false;
    this.touch.right = false;
    this.touch.jump = false;
    for (const button of document.querySelectorAll('[data-control].is-pressed')) {
      button.classList.remove('is-pressed');
    }
  }
}
