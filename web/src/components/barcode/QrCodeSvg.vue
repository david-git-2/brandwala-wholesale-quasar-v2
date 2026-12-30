<template>
  <div
    class="tf-qr-svg"
    :style="{ width: `${size}px`, height: `${size}px` }"
    role="img"
    :aria-label="`QR code ${value}`"
    v-html="svgMarkup"
  />
</template>

<script setup lang="ts">
import { ref, watch } from 'vue';
import { generateQrSvgMarkup } from './barcodeSvgExport';

const props = withDefaults(
  defineProps<{
    value: string;
    size?: number;
    margin?: number;
    errorCorrectionLevel?: 'L' | 'M' | 'Q' | 'H';
  }>(),
  {
    size: 72,
    margin: 1,
    errorCorrectionLevel: 'M',
  },
);

const svgMarkup = ref('');
let renderToken = 0;

const render = async () => {
  const token = ++renderToken;
  if (!props.value.trim()) {
    svgMarkup.value = '';
    return;
  }
  try {
    const svg = await generateQrSvgMarkup(props.value, {
      margin: props.margin,
      errorCorrectionLevel: props.errorCorrectionLevel,
    });
    if (token === renderToken) {
      svgMarkup.value = svg;
    }
  } catch (err) {
    console.error('QR code rendering error:', err);
    if (token === renderToken) {
      svgMarkup.value = '';
    }
  }
};

watch(
  () => [props.value, props.margin, props.errorCorrectionLevel],
  () => {
    void render();
  },
  { immediate: true },
);
</script>

<style scoped>
.tf-qr-svg {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  background: #ffffff;
  flex-shrink: 0;
}

.tf-qr-svg :deep(svg) {
  display: block;
  width: 100%;
  height: 100%;
}
</style>
