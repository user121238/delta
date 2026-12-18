import { useEffect } from 'react';
import { X } from 'lucide-react';

interface Props {
  url: string | null;
  onClose: () => void;
}

export function ImageLightbox({ url, onClose }: Props) {
  useEffect(() => {
    if (!url) return;
    function onKeyDown(e: KeyboardEvent) {
      if (e.key === 'Escape') onClose();
    }
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [url, onClose]);

  if (!url) return null;

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/80 p-4"
      onClick={onClose}
    >
      <button
        type="button"
        onClick={onClose}
        className="absolute right-4 top-4 rounded-full bg-white/15 p-2 text-white hover:bg-white/25"
        title="关闭大图"
      >
        <X className="h-5 w-5" />
      </button>
      <img
        src={url}
        alt="大图"
        onClick={(e) => e.stopPropagation()}
        className="max-h-[88vh] max-w-full rounded-xl object-contain"
      />
    </div>
  );
}
